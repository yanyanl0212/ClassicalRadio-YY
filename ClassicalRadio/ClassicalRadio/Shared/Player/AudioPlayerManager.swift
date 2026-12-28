import Foundation
import AVFoundation
import MediaPlayer
import Combine

@MainActor
final class AudioPlayerManager: ObservableObject {
    static let shared = AudioPlayerManager()

    @Published var currentItem: PlaybackItem?
    @Published var isPlaying = false {
        didSet {
            // iOS suspends the app soon after playback stops, so a recording cannot go on.
            if !isPlaying {
                RadioRecorder.shared.stop()
            }
        }
    }
    @Published var isBuffering = false
    @Published var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var playbackRate: Float = 1.0
    /// The app's own volume, from 0 to 1. The system volume is not touched.
    @Published var volume = SavedVolume.read(from: .standard) {
        didSet {
            player?.volume = volume
            UserDefaults.standard.set(volume, forKey: SavedVolume.storageKey)
            if volume > 0 {
                isMuted = false
            }
        }
    }
    @Published var isMuted = false {
        didSet { player?.isMuted = isMuted }
    }
    @Published var errorMessage: String?
    @Published var errorDetail: String?

    /// 独立于字幕管线的电台实时曲目元数据（收到 ICY/timedMetadata 后主线程零延迟直发，不经过任何防抖或延迟队列）
    @Published var currentTrackTitle: String?
    var liveSubtitle: String? { currentTrackTitle }
    /// 独立的电台曲目历史数组（仅由 ICY / timedMetadata 回调写入，严禁写入语音字幕）
    @Published var trackHistory: [TrackHistoryEntry] = []
    /// The picture of what is playing: the same one in the mini bar, on the player page and on the lock screen.
    @Published var currentCover: Cover?

    // 字幕控制与播客时间轴字幕
    @Published var subtitlesEnabled = true
    @Published var isSubtitleLocked = false {
        didSet {
            if isSubtitleLocked {
                frozenPreviousLine = rawPreviousSubtitleLine
                frozenCurrentLine = rawCurrentSubtitleLine
            }
        }
    }
    @Published var transcriptCues: [TranscriptCue] = []
    @Published var activeCueIndex: Int?
    @Published var isLoadingTranscript = false
    @Published var transcriptLoadNote: String?
    /// The name of the language that is spoken, when captions cannot recognise it.
    @Published var unsupportedCaptionLanguage: String?
    /// The user asked for captions in that language. The reason shows where the captions would.
    @Published var captionsRefused = false

    var frozenPreviousLine = ""
    var frozenCurrentLine = ""

    @Published var activeSleepTimer: SleepTimerOption = .off
    @Published var activeSleepMinutes: Int = 0
    @Published var sleepSecondsRemaining: Int = 0
    /// 暴露当前活跃的 AVPlayer，供 macOS AVRoutePickerView 绑定音频投送路由
    @Published private(set) var activeAVPlayer: AVPlayer?
    /// 播客待播队列（按顺序自动连播，UserDefaults 持久化）
    @Published var podcastQueue: [QueuedPodcastEpisode] = []
    /// 播客播放历史记录（按最近播放时间倒序，UserDefaults 持久化）
    @Published var podcastPlayHistory: [PodcastPlayHistoryEntry] = []
    @Published var lastPlayedRadio: Subscription?
    /// Set while the item that plays began because the one before it ended, not because the user chose it.
    var itemStartedByItself: PlaybackItem?
    /// True after a change between radio and podcast, until the user dismisses the way back.
    var lastRadioPlayedAt: Date?

    let podcastQueueStorageKey = "classical_radio_podcast_queue_v1"
    let podcastHistoryStorageKey = "classical_radio_podcast_history_v1"
    let lastRadioStorageKey = "classical_radio_last_live_station_v1"
    let lastRadioDateStorageKey = "classical_radio_last_live_at_v1"
    /// What the speaker button does. At volume 0 unmuting would change nothing, so the sound comes back.
    func toggleMute() {
        if volume == 0 {
            volume = 0.5
        } else {
            isMuted.toggle()
        }
    }

    let transcriber = LiveStreamTranscriber()
    /// Where the caption language of what starts playing is saved. Set by the app.
    var subscriptions: SubscriptionStore?

    var player: AVPlayer?
    var timeObserverToken: Any?
    var statusObserver: NSKeyValueObservation?
    var timeControlObserver: NSKeyValueObservation?
    var endObserver: NSObjectProtocol?
    var failedToEndObserver: NSObjectProtocol?
    var metadataOutput: AVPlayerItemMetadataOutput?

    /// 标准播客播放器 User-Agent，避免被播客托管平台或 CDN 防盗链拦截
    static let podcastUserAgent: String = {
        #if os(iOS)
        return "AppleCoreMedia/1.0.0.21F79 (iPhone; U; CPU OS 17_5 like Mac OS X; en_us)"
        #else
        return "AppleCoreMedia/1.0.0.21F79 (Macintosh; U; Intel Mac OS X 14_5; en_us)"
        #endif
    }()
    var metadataDelegate: StreamMetadataDelegate?
    var sleepTimer: Timer?
    var remoteCommandsConfigured = false
    var isSeeking = false

    #if os(iOS)
    var interruptionObserver: NSObjectProtocol?
    var routeChangeObserver: NSObjectProtocol?
    #endif

    var lastSavedHistoryProgressAt: Date = .distantPast
    /// Set until the new episode is ready to seek. The time observer reports 0 before that.
    var pendingResumePosition: Double?

    var nowPlayingArtwork: MPMediaItemArtwork?
    var artworkLoading: Task<Void, Never>?
    private var podcastCoverObserver: AnyCancellable?

    private init() {
        // A podcast's cover can be learned after its episode has started.
        podcastCoverObserver = PodcastCoverStore.shared.$urls
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateCover() }
        transcriber.playbackTimeProvider = { [weak self] in
            self?.currentTime ?? 0
        }
        transcriber.playbackPlayingProvider = { [weak self] in
            self?.isPlaying ?? false
        }
        transcriber.liveContextualHintsProvider = { [weak self] in
            guard let self, let current = self.currentItem, current.isLive else { return [] }
            var hints: [String] = [current.title]
            if let track = self.liveSubtitle, !track.isEmpty {
                hints.append(track)
                let tokens = track
                    .components(separatedBy: CharacterSet(charactersIn: "-–—:,;/()"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.count >= 2 }
                hints.append(contentsOf: tokens)
            }
            return hints
        }
        // 仅电台直播：读取 AVPlayer 当前实际缓冲领先秒数，用于自动校准直播字幕延迟补偿
        transcriber.livePlaybackBufferDelayProvider = { [weak self] in
            guard let self,
                  let currentItem = self.currentItem, currentItem.isLive,
                  let playerItem = self.player?.currentItem else { return nil }
            let playTime = playerItem.currentTime().seconds
            guard playTime.isFinite else { return nil }
            for value in playerItem.loadedTimeRanges {
                let range = value.timeRangeValue
                let start = range.start.seconds
                let end = start + range.duration.seconds
                if start.isFinite && end.isFinite && playTime >= start - 1.0 && playTime <= end + 1.0 {
                    let bufferedAhead = end - playTime
                    if bufferedAhead.isFinite && bufferedAhead >= 0 {
                        return bufferedAhead
                    }
                }
            }
            return nil
        }
        transcriber.liveHLSPlayerPointProvider = { [weak self] in
            guard let self, self.currentItem?.isLive == true, let date = self.player?.currentItem?.currentDate() else { return nil }
            return HLSPlayerPoint(at: ProcessInfo.processInfo.systemUptime, date: date)
        }
        transcriber.onPodcastAudioNeeded = { [weak self] in
            guard case .episode(let subscriptionID, let podcastName, let episode) = self?.currentItem else { return }
            PodcastDownloadStore.shared.download(
                DownloadedEpisode(subscriptionID: subscriptionID, podcastName: podcastName, episode: episode)
            )
        }
        loadPodcastQueueAndHistory()
        configureAudioSession()
        configureRemoteCommandsIfNeeded()
        observeSystemEvents()
    }

    // MARK: - Playback Controls

    func playLive(subscription: Subscription) {
        guard let url = subscription.url else {
            errorMessage = "直播流地址无效"
            return
        }
        lastPlayedRadio = subscription
        lastRadioPlayedAt = Date()
        saveLastRadio()
        startPlayback(item: .live(subscriptionID: subscription.id, name: subscription.name, url: url))
    }

    func resumeLastRadio() {
        guard let station = lastPlayedRadio else { return }
        playLive(subscription: station)
    }

    func playEpisode(_ episode: Episode, from subscription: Subscription) {
        startPlayback(item: .episode(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode))
    }

    func playFromHistory(_ entry: PodcastPlayHistoryEntry) {
        startPlayback(item: .episode(
            subscriptionID: entry.subscriptionID,
            podcastName: entry.podcastName,
            episode: entry.episode
        ))
    }

    func playFavorite(_ favorite: FavoriteEpisode) {
        startPlayback(item: .episode(
            subscriptionID: favorite.subscriptionID,
            podcastName: favorite.podcastName,
            episode: favorite.episode
        ))
    }

    func playDownload(_ entry: DownloadedEpisode) {
        startPlayback(item: .episode(
            subscriptionID: entry.subscriptionID,
            podcastName: entry.podcastName,
            episode: entry.episode
        ))
    }

    func playRecording(_ recording: Recording) {
        startPlayback(item: .recording(recording, file: RadioRecorder.shared.fileURL(for: recording)))
    }

    func deleteRecording(_ recording: Recording) {
        if currentItem?.isPlaying(recording) == true {
            stop()
        }
        RadioRecorder.shared.delete(recording)
    }

    func startPlayback(item: PlaybackItem) {
        saveCurrentPodcastProgress(force: true)
        configureAudioSession()
        errorMessage = nil
        errorDetail = nil

        if currentItem == item, let player {
            if isPlaying {
                pause()
            } else {
                resumePlayback(on: player)
            }
            return
        }

        teardownPlayerObservers()
        transcriber.stop(clearHistory: true)
        captionsRefused = false

        itemStartedByItself = nil
        currentItem = item
        if let subscriptions {
            loadCaptionLanguage(for: item, from: subscriptions)
        }
        if case .episode(let subID, _, let episode) = item {
            pendingResumePosition = resumePosition(subscriptionID: subID, episodeID: episode.id)
        } else {
            pendingResumePosition = nil
        }
        currentTime = pendingResumePosition ?? 0
        duration = 0
        currentTrackTitle = nil
        trackHistory = []
        updateCover()
        transcriptCues = []
        activeCueIndex = nil
        // A transcript still on its way belongs to the item before, and its answer is dropped.
        isLoadingTranscript = false
        transcriptLoadNote = nil
        isSubtitleLocked = false
        frozenPreviousLine = ""
        frozenCurrentLine = ""
        isBuffering = true
        isPlaying = false

        if case .episode(let subID, let podcastName, let episode) = item {
            recordEpisodeStarted(subscriptionID: subID, podcastName: podcastName, episode: episode)
        }

        let asset: AVURLAsset
        if item.isLive {
            asset = AVURLAsset(url: item.url)
        } else if case .recording(_, let file) = item {
            // A raw stream has no index, so without this the length and seeking are only a guess.
            asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        } else if let localFile = PodcastAudioCache.shared.localFile(for: item.url) {
            // Captions recognised from this file are placed by its exact times.
            asset = AVURLAsset(url: localFile, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        } else {
            asset = AVURLAsset(
                url: item.url,
                options: [
                    AVURLAssetHTTPUserAgentKey: Self.podcastUserAgent,
                    "AVURLAssetHTTPHeaderFieldsKey": [
                        "User-Agent": Self.podcastUserAgent,
                        "Accept": "*/*"
                    ]
                ]
            )
        }
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = item.isLive ? 1.5 : 10.0

        if item.isLive {
            attachMetadataOutput(to: playerItem, for: item)
        } else if let transcriptURL = item.transcriptURL {
            loadTranscript(from: transcriptURL, for: item)
        } else {
            transcriptLoadNote = "该播客单集未提供 SRT/VTT 时间轴字幕。"
        }

        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        // External playback is AirPlay video: the receiver opens a video player for plain audio.
        newPlayer.allowsExternalPlayback = false
        newPlayer.volume = volume
        newPlayer.isMuted = isMuted
        player = newPlayer
        activeAVPlayer = newPlayer

        observe(player: newPlayer, item: playerItem)
        newPlayer.play()
        if !item.isLive {
            newPlayer.rate = playbackRate
        }

        updateRemoteCommandAvailability()
        updateNowPlayingInfo()
    }

    func resumePlayback(on player: AVPlayer) {
        configureAudioSession()
        errorMessage = nil
        errorDetail = nil
        player.play()
        if let currentItem, !currentItem.isLive {
            player.rate = playbackRate
        }
        isPlaying = true
        transcriber.handlePlaybackResumed()
        updateNowPlayingInfo()
    }

    func setPlaybackRate(_ rate: Float) {
        guard rate != playbackRate else { return }
        playbackRate = rate
        if let player, let currentItem, !currentItem.isLive, isPlaying {
            player.rate = rate
        }
        // 倍速切换时清理旧识别缓冲并重新按新速度对齐时间轴
        transcriber.resetForSeekOrRateChange()
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            pause()
        } else {
            resumePlayback(on: player)
        }
    }

    func pause() {
        saveCurrentPodcastProgress(force: true)
        player?.pause()
        isPlaying = false
        isBuffering = false
        transcriber.handlePlaybackPaused()
        updateNowPlayingInfo()
    }

    func stop() {
        pause()
        transcriber.stop(clearHistory: true)
        captionsRefused = false
        teardownPlayerObservers()
        player = nil
        activeAVPlayer = nil
        currentItem = nil
        currentTime = 0
        duration = 0
        currentTrackTitle = nil
        trackHistory = []
        updateCover()
        transcriptCues = []
        activeCueIndex = nil
        // A transcript still on its way belongs to the item before, and its answer is dropped.
        isLoadingTranscript = false
        transcriptLoadNote = nil
        isSubtitleLocked = false
        errorMessage = nil
        errorDetail = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func skip(by seconds: Double) {
        guard let currentItem, !currentItem.isLive else { return }
        let target = max(0, min(duration > 0 ? duration : currentTime + seconds, currentTime + seconds))
        seek(to: target)
    }

    func seek(to seconds: Double) {
        guard let player, let currentItem, !currentItem.isLive else { return }
        isSeeking = true
        pendingResumePosition = nil
        currentTime = seconds
        syncActiveTranscriptCue(at: seconds)
        transcriber.playbackTimeChanged(seconds)
        let cmTime = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSeeking = false
                // 跳转完成后立即清理旧缓冲并从新时间点重建识别任务
                self.transcriber.resetForSeekOrRateChange()
                self.updateNowPlayingInfo()
            }
        }
    }

    func updateDuration(from item: AVPlayerItem) {
        guard let currentItem, !currentItem.isLive else {
            duration = 0
            return
        }
        let seconds = item.duration.seconds
        if seconds.isFinite && seconds > 0 {
            duration = seconds
        }
    }

    // MARK: - Formatters

    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
