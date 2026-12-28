import Foundation
import AVFoundation
import MediaPlayer
import Combine
#if os(macOS)
import AppKit
#endif

@MainActor
final class AudioPlayerManager: ObservableObject {
    static let shared = AudioPlayerManager()

    @Published private(set) var currentItem: PlaybackItem?
    @Published private(set) var isPlaying = false {
        didSet {
            // iOS suspends the app soon after playback stops, so a recording cannot go on.
            if !isPlaying {
                RadioRecorder.shared.stop()
            }
        }
    }
    @Published private(set) var isBuffering = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var playbackRate: Float = 1.0
    @Published private(set) var errorMessage: String?
    @Published private(set) var errorDetail: String?

    /// 独立于字幕管线的电台实时曲目元数据（收到 ICY/timedMetadata 后主线程零延迟直发，不经过任何防抖或延迟队列）
    @Published private(set) var currentTrackTitle: String?
    var liveSubtitle: String? { currentTrackTitle }
    /// 独立的电台曲目历史数组（仅由 ICY / timedMetadata 回调写入，严禁写入语音字幕）
    @Published private(set) var trackHistory: [TrackHistoryEntry] = []
    /// The picture of what is playing: the same one in the mini bar, on the player page and on the lock screen.
    @Published private(set) var currentCover: Cover?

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
    @Published private(set) var transcriptCues: [TranscriptCue] = []
    @Published private(set) var activeCueIndex: Int?
    @Published private(set) var isLoadingTranscript = false
    @Published private(set) var transcriptLoadNote: String?

    private var frozenPreviousLine = ""
    private var frozenCurrentLine = ""

    @Published private(set) var activeSleepTimer: SleepTimerOption = .off
    @Published private(set) var activeSleepMinutes: Int = 0
    @Published private(set) var sleepSecondsRemaining: Int = 0
    /// 暴露当前活跃的 AVPlayer，供 macOS AVRoutePickerView 绑定音频投送路由
    @Published private(set) var activeAVPlayer: AVPlayer?
    /// 播客待播队列（按顺序自动连播，UserDefaults 持久化）
    @Published private(set) var podcastQueue: [QueuedPodcastEpisode] = []
    /// 播客播放历史记录（按最近播放时间倒序，UserDefaults 持久化）
    @Published private(set) var podcastPlayHistory: [PodcastPlayHistoryEntry] = []
    @Published private(set) var lastPlayedRadio: Subscription?
    /// True after a change between radio and podcast, until the user dismisses the way back.
    private var lastRadioPlayedAt: Date?

    private let podcastQueueStorageKey = "classical_radio_podcast_queue_v1"
    private let podcastHistoryStorageKey = "classical_radio_podcast_history_v1"
    private let lastRadioStorageKey = "classical_radio_last_live_station_v1"
    private let lastRadioDateStorageKey = "classical_radio_last_live_at_v1"

    let transcriber = LiveStreamTranscriber()

    private var player: AVPlayer?
    private var timeObserverToken: Any?
    private var statusObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failedToEndObserver: NSObjectProtocol?
    private var metadataOutput: AVPlayerItemMetadataOutput?

    /// 标准播客播放器 User-Agent，避免被播客托管平台或 CDN 防盗链拦截
    private static let podcastUserAgent: String = {
        #if os(iOS)
        return "AppleCoreMedia/1.0.0.21F79 (iPhone; U; CPU OS 17_5 like Mac OS X; en_us)"
        #else
        return "AppleCoreMedia/1.0.0.21F79 (Macintosh; U; Intel Mac OS X 14_5; en_us)"
        #endif
    }()
    private var metadataDelegate: StreamMetadataDelegate?
    private var sleepTimer: Timer?
    private var remoteCommandsConfigured = false
    private var isSeeking = false

    #if os(iOS)
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    #endif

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

    var isSleepTimerActive: Bool {
        sleepSecondsRemaining > 0
    }

    var sleepRemainingText: String? {
        guard sleepSecondsRemaining > 0 else { return nil }
        let minutes = sleepSecondsRemaining / 60
        let seconds = sleepSecondsRemaining % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var hasTimedTranscript: Bool {
        !transcriptCues.isEmpty
    }

    private var rawPreviousSubtitleLine: String {
        guard let currentItem else { return "" }
        if !currentItem.isLive {
            if let idx = activeCueIndex, idx > 0, idx - 1 < transcriptCues.count {
                return transcriptCues[idx - 1].text
            }
            if transcriber.isActive && !transcriber.previousSentence.isEmpty {
                return transcriber.previousSentence
            }
            return ""
        }
        if transcriber.isActive && !transcriber.previousSentence.isEmpty {
            return transcriber.previousSentence
        }
        return ""
    }

    private var rawCurrentSubtitleLine: String {
        guard let currentItem else { return "" }
        if !currentItem.isLive {
            if let idx = activeCueIndex, idx < transcriptCues.count {
                return transcriptCues[idx].text
            }
            if transcriber.isActive && !transcriber.currentSentence.isEmpty {
                return transcriber.currentSentence
            }
            return ""
        }
        if transcriber.isActive && !transcriber.currentSentence.isEmpty {
            return transcriber.currentSentence
        }
        return ""
    }

    var displayedPreviousLine: String {
        isSubtitleLocked ? frozenPreviousLine : rawPreviousSubtitleLine
    }

    var displayedCurrentLine: String {
        isSubtitleLocked ? frozenCurrentLine : rawCurrentSubtitleLine
    }

    /// 独立字幕历史（仅包含播客时间轴字幕或语音识别口播字幕，绝不混入电台曲目元数据）
    var subtitleHistoryItems: [SubtitleHistoryItem] {
        guard let currentItem else { return [] }
        if !currentItem.isLive && !transcriptCues.isEmpty {
            return transcriptCues.map { cue in
                SubtitleHistoryItem(
                    timestampLabel: cue.formattedStartTime,
                    text: cue.text,
                    sourceLabel: "时间轴字幕",
                    seekTime: cue.startTime
                )
            }
        }
        // Recognised ahead of playback: every line there is, like a transcript, also those playback has not reached.
        if !currentItem.isLive, transcriber.lookAheadPlayhead != nil {
            return transcriber.lookAheadCues.map {
                SubtitleHistoryItem(cue: $0, sourceLabel: LiveStreamTranscriber.lookAheadSourceLabel)
            }
        }
        return transcriber.history
    }

    func copyAllSubtitlesToClipboard() -> String {
        copySpeechSubtitlesToClipboard(newestFirst: false)
    }

    func copySpeechSubtitlesToClipboard(newestFirst: Bool = false) -> String {
        let items = subtitleHistoryItems
        if items.isEmpty {
            if let currentItem, currentItem.isLive {
                let liveLines = [transcriber.previousSentence, transcriber.currentSentence]
                    .filter { !$0.isEmpty }
                let ordered = newestFirst ? Array(liveLines.reversed()) : liveLines
                return ordered.joined(separator: "\n")
            }
            return [displayedPreviousLine, displayedCurrentLine]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        let ordered = newestFirst ? Array(items.reversed()) : items
        return ordered.map { "[\($0.timestampLabel)] \($0.text)" }.joined(separator: "\n")
    }

    func copyTrackHistoryToClipboard() -> String {
        guard !trackHistory.isEmpty else { return "" }
        return trackHistory
            .map { "[\($0.formattedTime)] \($0.title) — \($0.stationName)" }
            .joined(separator: "\n")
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

    /// What was heard last, for when nothing plays.
    var lastListened: ResumeTarget? {
        ResumeTarget.latest(radio: lastPlayedRadio, radioPlayedAt: lastRadioPlayedAt, podcast: lastPlayedPodcastEntry)
    }

    /// The other kind heard before the current one: the episode while a station plays, and the station while an episode plays.
    var switchBackTarget: ResumeTarget? {
        guard let currentItem else { return nil }
        if currentItem.isLive {
            return lastPlayedPodcastEntry.map(ResumeTarget.podcast)
        }
        return lastPlayedRadio.map(ResumeTarget.radio)
    }

    func resume(_ target: ResumeTarget) {
        switch target {
        case .radio(let station):
            playLive(subscription: station)
        case .podcast(let entry):
            playFromHistory(entry)
        }
    }

    private var lastSavedHistoryProgressAt: Date = .distantPast
    /// Set until the new episode is ready to seek. The time observer reports 0 before that.
    private var pendingResumePosition: Double?

    var lastPlayedPodcastEntry: PodcastPlayHistoryEntry? {
        podcastPlayHistory.first
    }

    func playEpisode(_ episode: Episode, from subscription: Subscription) {
        startPlayback(item: .episode(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode))
    }

    func resumePodcast(from entry: PodcastPlayHistoryEntry) {
        playFromHistory(entry)
    }

    /// Where the user stopped in an episode, or nil to start from the beginning.
    func resumePosition(subscriptionID: UUID, episodeID: String) -> Double? {
        let key = "\(subscriptionID.uuidString)|\(episodeID)"
        return podcastPlayHistory.first { $0.uniqueEpisodeKey == key }?.resumePosition
    }

    // MARK: - 播客播放列表（Up Next 队列）与播放历史

    /// 将指定播客单集插入「下一集播放」（队列首位，紧随当前正在播放的单集之后）
    func playNext(episode: Episode, from subscription: Subscription) {
        playNext(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode)
    }

    func playNext(subscriptionID: UUID, podcastName: String, episode: Episode) {
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        podcastQueue.removeAll { $0.uniqueEpisodeKey == key }
        let entry = QueuedPodcastEpisode(
            subscriptionID: subscriptionID,
            podcastName: podcastName,
            episode: episode
        )
        podcastQueue.insert(entry, at: 0)
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    /// 将指定播客单集按先加先播（FIFO）顺序追加到播放列表末尾；若已在队列中则保留原有顺位不打乱队列
    func appendToQueue(episode: Episode, from subscription: Subscription) {
        appendToQueue(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode)
    }

    func appendToQueue(subscriptionID: UUID, podcastName: String, episode: Episode) {
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        guard !podcastQueue.contains(where: { $0.uniqueEpisodeKey == key }) else {
            return
        }
        let entry = QueuedPodcastEpisode(
            subscriptionID: subscriptionID,
            podcastName: podcastName,
            episode: episode
        )
        podcastQueue.append(entry)
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func queuePosition(subscriptionID: UUID, episodeID: String) -> Int? {
        let key = "\(subscriptionID.uuidString)|\(episodeID)"
        guard let idx = podcastQueue.firstIndex(where: { $0.uniqueEpisodeKey == key }) else {
            return nil
        }
        return idx + 1
    }

    func removeFromQueue(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where podcastQueue.indices.contains(index) {
            podcastQueue.remove(at: index)
        }
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func removeFromQueue(_ entry: QueuedPodcastEpisode) {
        podcastQueue.removeAll { $0.id == entry.id }
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func moveQueueItems(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().compactMap { podcastQueue.indices.contains($0) ? podcastQueue[$0] : nil }
        guard !moving.isEmpty else { return }
        var adjustedDestination = destination
        for index in source where index < destination {
            adjustedDestination -= 1
        }
        for index in source.sorted(by: >) where podcastQueue.indices.contains(index) {
            podcastQueue.remove(at: index)
        }
        let clamped = max(0, min(adjustedDestination, podcastQueue.count))
        podcastQueue.insert(contentsOf: moving, at: clamped)
        savePodcastQueue()
    }

    func moveQueueItemUp(_ entry: QueuedPodcastEpisode) {
        guard let idx = podcastQueue.firstIndex(where: { $0.id == entry.id }), idx > 0 else { return }
        podcastQueue.swapAt(idx, idx - 1)
        savePodcastQueue()
    }

    func moveQueueItemDown(_ entry: QueuedPodcastEpisode) {
        guard let idx = podcastQueue.firstIndex(where: { $0.id == entry.id }),
              idx + 1 < podcastQueue.count else { return }
        podcastQueue.swapAt(idx, idx + 1)
        savePodcastQueue()
    }

    func clearPodcastQueue() {
        podcastQueue.removeAll()
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func playQueuedEpisode(_ entry: QueuedPodcastEpisode) {
        podcastQueue.removeAll { $0.id == entry.id }
        savePodcastQueue()
        startPlayback(item: .episode(
            subscriptionID: entry.subscriptionID,
            podcastName: entry.podcastName,
            episode: entry.episode
        ))
    }

    @discardableResult
    func playNextInQueue() -> Bool {
        guard !podcastQueue.isEmpty else { return false }
        let next = podcastQueue.removeFirst()
        savePodcastQueue()
        startPlayback(item: .episode(
            subscriptionID: next.subscriptionID,
            podcastName: next.podcastName,
            episode: next.episode
        ))
        return true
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

    func removeFromHistory(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where podcastPlayHistory.indices.contains(index) {
            podcastPlayHistory.remove(at: index)
        }
        savePodcastHistory()
    }

    func removeFromHistory(_ entry: PodcastPlayHistoryEntry) {
        podcastPlayHistory.removeAll { $0.id == entry.id }
        savePodcastHistory()
    }

    /// Adds the queued and heard episodes of a backup that are not here yet. Returns how many heard ones were added.
    @discardableResult
    func restore(queue: [QueuedPodcastEpisode], history: [PodcastPlayHistoryEntry]) -> Int {
        let queued = Set(podcastQueue.map(\.uniqueEpisodeKey))
        podcastQueue.append(contentsOf: queue.filter { !queued.contains($0.uniqueEpisodeKey) })
        savePodcastQueue()

        let heard = Set(podcastPlayHistory.map(\.uniqueEpisodeKey))
        let missing = history.filter { !heard.contains($0.uniqueEpisodeKey) }
        podcastPlayHistory.append(contentsOf: missing)
        podcastPlayHistory.sort { $0.playedAt > $1.playedAt }
        savePodcastHistory()
        updateRemoteCommandAvailability()
        return missing.count
    }

    func clearPodcastHistory() {
        podcastPlayHistory.removeAll()
        savePodcastHistory()
    }

    private func recordEpisodeStarted(subscriptionID: UUID, podcastName: String, episode: Episode) {
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        let existingPosition = podcastPlayHistory.first(where: { $0.uniqueEpisodeKey == key })?.lastPositionSeconds
        // 如果即将播放的单集正好在待播队列里，将其移出队列避免播完后重复再播同一集
        let oldCount = podcastQueue.count
        podcastQueue.removeAll { $0.uniqueEpisodeKey == key }
        if podcastQueue.count != oldCount {
            savePodcastQueue()
        }

        podcastPlayHistory.removeAll { $0.uniqueEpisodeKey == key }
        let entry = PodcastPlayHistoryEntry(
            subscriptionID: subscriptionID,
            podcastName: podcastName,
            episode: episode,
            playedAt: Date(),
            completed: false,
            lastPositionSeconds: existingPosition
        )
        podcastPlayHistory.insert(entry, at: 0)
        if podcastPlayHistory.count > 100 {
            podcastPlayHistory.removeLast(podcastPlayHistory.count - 100)
        }
        savePodcastHistory()
    }

    private func saveCurrentPodcastProgress(force: Bool = false) {
        guard case .episode(let subscriptionID, _, let episode) = currentItem else { return }
        guard force || Date().timeIntervalSince(lastSavedHistoryProgressAt) >= 5 else { return }
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        guard let idx = podcastPlayHistory.firstIndex(where: { $0.uniqueEpisodeKey == key }),
              !podcastPlayHistory[idx].completed else { return }
        let sec = max(0, currentTime)
        guard sec.isFinite else { return }
        podcastPlayHistory[idx].lastPositionSeconds = sec
        lastSavedHistoryProgressAt = Date()
        savePodcastHistory()
    }

    private func markEpisodeCompletedInHistory(subscriptionID: UUID, episodeID: String) {
        let key = "\(subscriptionID.uuidString)|\(episodeID)"
        guard let idx = podcastPlayHistory.firstIndex(where: { $0.uniqueEpisodeKey == key }) else { return }
        podcastPlayHistory[idx].completed = true
        podcastPlayHistory[idx].lastPositionSeconds = nil
        podcastPlayHistory[idx].playedAt = Date()
        savePodcastHistory()
    }

    private func loadPodcastQueueAndHistory() {
        if let queueData = UserDefaults.standard.data(forKey: podcastQueueStorageKey),
           let decodedQueue = try? JSONDecoder().decode([QueuedPodcastEpisode].self, from: queueData) {
            podcastQueue = decodedQueue
        }
        if let historyData = UserDefaults.standard.data(forKey: podcastHistoryStorageKey),
           let decodedHistory = try? JSONDecoder().decode([PodcastPlayHistoryEntry].self, from: historyData) {
            podcastPlayHistory = decodedHistory
        }
        if let radioData = UserDefaults.standard.data(forKey: lastRadioStorageKey),
           let decodedRadio = try? JSONDecoder().decode(Subscription.self, from: radioData) {
            lastPlayedRadio = decodedRadio
        }
        lastRadioPlayedAt = UserDefaults.standard.object(forKey: lastRadioDateStorageKey) as? Date
    }

    private func saveLastRadio() {
        guard let lastPlayedRadio,
              let data = try? JSONEncoder().encode(lastPlayedRadio) else { return }
        UserDefaults.standard.set(data, forKey: lastRadioStorageKey)
        UserDefaults.standard.set(lastRadioPlayedAt, forKey: lastRadioDateStorageKey)
    }

    private func savePodcastQueue() {
        guard let data = try? JSONEncoder().encode(podcastQueue) else { return }
        UserDefaults.standard.set(data, forKey: podcastQueueStorageKey)
    }

    private func savePodcastHistory() {
        guard let data = try? JSONEncoder().encode(podcastPlayHistory) else { return }
        UserDefaults.standard.set(data, forKey: podcastHistoryStorageKey)
    }

    private func startPlayback(item: PlaybackItem) {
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

        currentItem = item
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

    private func resumePlayback(on player: AVPlayer) {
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

    // MARK: - Sleep Timer

    func setSleepTimer(_ option: SleepTimerOption) {
        setSleepTimerMinutes(option.rawValue)
    }

    /// 支持按分钟自定义睡眠定时（0 表示关闭，1...120 表示对应分钟数）
    func setSleepTimerMinutes(_ minutes: Int) {
        sleepTimer?.invalidate()
        sleepTimer = nil

        let clamped = max(0, min(120, minutes))
        activeSleepMinutes = clamped
        activeSleepTimer = SleepTimerOption(rawValue: clamped) ?? .off

        guard clamped > 0 else {
            sleepSecondsRemaining = 0
            return
        }

        sleepSecondsRemaining = clamped * 60
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.sleepSecondsRemaining > 1 {
                    self.sleepSecondsRemaining -= 1
                } else {
                    self.pause()
                    self.transcriber.stop()
                    self.setSleepTimerMinutes(0)
                }
            }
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

    // MARK: - Observers

    private func observe(player: AVPlayer, item: AVPlayerItem) {
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor in
                guard let self else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.errorMessage = nil
                    self.errorDetail = nil
                    self.updateDuration(from: observedItem)
                    if let position = self.pendingResumePosition {
                        self.seek(to: position)
                    }
                    if let currentItem = self.currentItem, currentItem.isLive, self.currentTrackTitle == nil {
                        self.inspectInitialAssetMetadata(from: observedItem, for: currentItem)
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    self.handlePlaybackFailure(for: observedItem, explicitError: observedItem.error)
                default:
                    break
                }
            }
        }

        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            Task { @MainActor in
                guard let self else { return }
                switch observedPlayer.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    self.isPlaying = true
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
                self.updateNowPlayingInfo()
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                if !self.isSeeking && self.pendingResumePosition == nil && time.seconds.isFinite {
                    self.currentTime = max(0, time.seconds)
                    self.syncActiveTranscriptCue(at: self.currentTime)
                    self.transcriber.playbackTimeChanged(self.currentTime)
                    self.saveCurrentPodcastProgress()
                }
                if let current = self.player?.currentItem {
                    self.updateDuration(from: current)
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let currentItem = self.currentItem else { return }
                if case .episode(let subID, _, let episode) = currentItem {
                    self.markEpisodeCompletedInHistory(subscriptionID: subID, episodeID: episode.id)
                    // 播完当前单集后，按最新播放列表顺序自动连播下一集
                    if self.playNextInQueue() {
                        return
                    }
                    self.isPlaying = false
                    self.currentTime = self.duration
                    self.transcriber.handlePlaybackPaused()
                    self.updateNowPlayingInfo()
                } else if case .recording = currentItem {
                    // Back to the start, so the play button works again.
                    self.pause()
                    self.seek(to: 0)
                }
            }
        }

        failedToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor in
                guard let self else { return }
                self.handlePlaybackFailure(for: item, explicitError: err ?? item.error)
            }
        }
    }

    /// 播放失败底层诊断：打印 domain/code/underlying/errorLog/URL，并对 HTTP 音频源探测真实状态码
    private func handlePlaybackFailure(for observedItem: AVPlayerItem, explicitError: Error?) {
        isBuffering = false
        isPlaying = false

        let nsError = (explicitError ?? observedItem.error) as NSError?
        let underlying = nsError?.userInfo[NSUnderlyingErrorKey] as? NSError
        let lastLogEvent = observedItem.errorLog()?.events.last
        let audioURL = (observedItem.asset as? AVURLAsset)?.url ?? currentItem?.url
        let urlText = audioURL?.absoluteString ?? "(unknown)"

        let domain = nsError?.domain ?? "UnknownDomain"
        let code = nsError?.code ?? -1
        let baseDescription = nsError?.localizedDescription ?? "无法连接到音频流"

        var diagnosticLines: [String] = [
            "Audio URL: \(urlText)",
            "Error: \(domain) (code \(code)) — \(baseDescription)"
        ]
        if let underlying {
            diagnosticLines.append("Underlying: \(underlying.domain) (code \(underlying.code)) — \(underlying.localizedDescription)")
        }
        if let event = lastLogEvent {
            let logURI = event.uri ?? "-"
            let logComment = event.errorComment ?? "-"
            diagnosticLines.append("ErrorLog: status=\(event.errorStatusCode), domain=\(event.errorDomain), comment=\(logComment), uri=\(logURI)")
        }

        let summaryBlock = diagnosticLines.joined(separator: "\n")
        print("[ClassicalRadio][PlaybackFailed]\n\(summaryBlock)")

        let isATSError = (domain == NSURLErrorDomain && code == NSURLErrorAppTransportSecurityRequiresSecureConnection)
            || (underlying?.domain == NSURLErrorDomain && underlying?.code == NSURLErrorAppTransportSecurityRequiresSecureConnection)

        let codeTag = underlying.map { "\($0.domain) \($0.code)" } ?? "\(domain) \(code)"
        if isATSError {
            errorMessage = "播放失败（ATS 拦截 HTTP，code -1022）：\(baseDescription)"
        } else if let statusCode = lastLogEvent?.errorStatusCode, statusCode >= 400 {
            errorMessage = "播放失败（HTTP \(statusCode) / \(codeTag)）：\(baseDescription)"
        } else {
            errorMessage = "播放失败（\(codeTag)）：\(baseDescription)"
        }
        errorDetail = summaryBlock
        updateNowPlayingInfo()

        // 对失败的 HTTP(S) 音频链接做轻量级 Range 探测，拿到真实 HTTP 状态码与服务器拒绝原因（如 403 geolocation）
        if let failedItem = currentItem,
           let probeURL = audioURL,
           let scheme = probeURL.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            probeFailedAudioURL(
                probeURL,
                for: failedItem,
                baseDiagnostic: summaryBlock,
                baseCodeTag: codeTag,
                baseDescription: baseDescription
            )
        }
    }

    private func probeFailedAudioURL(
        _ url: URL,
        for failedItem: PlaybackItem,
        baseDiagnostic: String,
        baseCodeTag: String,
        baseDescription: String
    ) {
        Task { [weak self] in
            var request = URLRequest(url: url, timeoutInterval: 8)
            request.httpMethod = "GET"
            request.setValue(Self.podcastUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("bytes=0-511", forHTTPHeaderField: "Range")
            request.setValue("*/*", forHTTPHeaderField: "Accept")

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { return }
                let status = http.statusCode
                let finalURL = http.url?.absoluteString ?? url.absoluteString
                let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "-"
                let snippet = String(data: data.prefix(512), encoding: .utf8)?
                    .replacingOccurrences(of: "\r", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                print("[ClassicalRadio][HTTPProbe] status=\(status) contentType=\(contentType) finalURL=\(finalURL) body=\(snippet)")

                let lowerSnippet = snippet.lowercased()
                let probeDetail = "\(baseDiagnostic)\nHTTP Probe: status=\(status), contentType=\(contentType)\nFinal URL: \(finalURL)"
                    + (snippet.isEmpty ? "" : "\nServer Response: \(snippet.prefix(240))")

                let friendlyMessage: String
                switch status {
                case 403:
                    if lowerSnippet.contains("geolocation") || lowerSnippet.contains("territory") || lowerSnippet.contains("geo") {
                        friendlyMessage = "播放失败（HTTP 403 · 地区版权限制）：该音频源限制当前所在地区访问"
                    } else {
                        friendlyMessage = "播放失败（HTTP 403 · 服务器拒绝访问）：请检查音频源权限或防盗链限制"
                    }
                case 401:
                    friendlyMessage = "播放失败（HTTP 401 · 需要登录鉴权）：该单集为受保护资源"
                case 404, 410:
                    friendlyMessage = "播放失败（HTTP \(status) · 音频链接已失效）：服务器找不到该音频文件"
                case 451:
                    friendlyMessage = "播放失败（HTTP 451 · 地区或版权受限）：当前地区无法播放该资源"
                case 200, 206:
                    friendlyMessage = "播放失败（HTTP \(status) 可达，但 \(baseCodeTag)）：\(baseDescription)"
                default:
                    friendlyMessage = "播放失败（HTTP \(status) / \(baseCodeTag)）：\(baseDescription)"
                }

                await MainActor.run {
                    guard let self, self.currentItem == failedItem, !self.isPlaying else { return }
                    self.errorMessage = friendlyMessage
                    self.errorDetail = probeDetail
                }
            } catch {
                let probeErr = error as NSError
                print("[ClassicalRadio][HTTPProbeError] \(probeErr.domain) (\(probeErr.code)): \(probeErr.localizedDescription)")
            }
        }
    }

    private func loadTranscript(from url: URL, for item: PlaybackItem) {
        isLoadingTranscript = true
        transcriptLoadNote = nil
        Task {
            do {
                let cues = try await TranscriptParser.fetchAndParse(from: url)
                guard self.currentItem == item else { return }
                self.transcriptCues = cues
                self.isLoadingTranscript = false
                if cues.isEmpty {
                    self.transcriptLoadNote = "字幕文件为空或格式不支持。"
                } else {
                    self.syncActiveTranscriptCue(at: self.currentTime)
                }
            } catch {
                guard self.currentItem == item else { return }
                self.isLoadingTranscript = false
                self.transcriptLoadNote = "字幕加载失败：\(error.localizedDescription)"
            }
        }
    }

    private func syncActiveTranscriptCue(at seconds: Double) {
        guard !transcriptCues.isEmpty else {
            activeCueIndex = nil
            return
        }
        // 查找当前播放时间戳对应的字幕句
        if let idx = transcriptCues.lastIndex(where: { seconds >= $0.startTime && seconds <= $0.endTime + 0.5 }) {
            if activeCueIndex != idx {
                activeCueIndex = idx
            }
        } else if let prev = transcriptCues.lastIndex(where: { $0.startTime <= seconds }) {
            if activeCueIndex != prev {
                activeCueIndex = prev
            }
        } else {
            activeCueIndex = nil
        }
    }

    private func updateDuration(from item: AVPlayerItem) {
        guard let currentItem, !currentItem.isLive else {
            duration = 0
            return
        }
        let seconds = item.duration.seconds
        if seconds.isFinite && seconds > 0 {
            duration = seconds
        }
    }

    private func attachMetadataOutput(to item: AVPlayerItem, for expectedItem: PlaybackItem) {
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        // 严格设为 0：让元数据尽量贴近当前实际播放时间点触发，不提前偏移
        output.advanceIntervalForDelegateInvocation = 0
        let delegate = StreamMetadataDelegate { [weak self] text in
            DispatchQueue.main.async {
                self?.updateLiveTrackTitle(text, for: expectedItem)
            }
        }
        output.setDelegate(delegate, queue: .main)
        item.add(output)
        metadataOutput = output
        metadataDelegate = delegate
    }

    /// 兜底：部分电台把首曲信息放在容器 metadata 而非 timedMetadata，readyToPlay 时立即读取一次
    private func inspectInitialAssetMetadata(from playerItem: AVPlayerItem, for expectedItem: PlaybackItem) {
        Task { [weak self] in
            guard let items = try? await playerItem.asset.load(.metadata), !items.isEmpty else { return }
            if let extracted = await StreamMetadataDelegate.extractTrackTitle(from: items) {
                DispatchQueue.main.async {
                    self?.updateLiveTrackTitle(extracted, for: expectedItem)
                }
            }
        }
    }

    /// 独立的电台曲目主线程直更新入口：不经过任何字幕延迟队列、防抖或锁定状态
    private func updateLiveTrackTitle(_ rawText: String, for expectedItem: PlaybackItem) {
        guard currentItem == expectedItem else { return }

        let cleaned = rawText
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty,
              !Self.isLiveAdOrNoisePlaceholder(cleaned) else { return }

        // 同一首曲目重复推送时直接跳过，避免界面闪烁刷新
        if let existing = currentTrackTitle,
           existing.caseInsensitiveCompare(cleaned) == .orderedSame {
            return
        }

        // 新曲目一到，立刻替换当前曲目并写入独立的曲目历史（对相邻重复曲目做去重）
        currentTrackTitle = cleaned
        updateCover()

        // Between tracks, some stations send their own name and website.
        if TrackTitleParts(cleaned).artist != expectedItem.title {
            TrackHistoryStore.shared.add(
                title: cleaned,
                stationID: expectedItem.subscriptionID,
                stationName: expectedItem.title
            )
            lookUpCover(ofTrack: cleaned, stationID: expectedItem.subscriptionID)
        }

        if let last = trackHistory.first,
           last.title.caseInsensitiveCompare(cleaned) == .orderedSame,
           last.stationName == expectedItem.title {
            updateNowPlayingInfo()
            return
        }

        trackHistory.insert(
            TrackHistoryEntry(
                title: cleaned,
                stationID: expectedItem.subscriptionID,
                stationName: expectedItem.title
            ),
            at: 0
        )
        if trackHistory.count > 100 {
            trackHistory.removeLast(trackHistory.count - 100)
        }
        updateNowPlayingInfo()
    }

    /// 过滤电台直播中常见的广告占位词或无意义提示，避免污染曲目参考与历史记录
    private static func isLiveAdOrNoisePlaceholder(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.count < 2 { return true }

        let exactBlocked: Set<String> = [
            "advert", "advertisement", "ad", "ads", "ad break", "adbreak",
            "commercial", "commercials", "commercial break", "sponsor", "sponsored",
            "underwriting", "break", "intermission", "station id", "id",
            "on air", "live", "unknown", "untitled", "n/a", "none", "null"
        ]
        if exactBlocked.contains(lower) {
            return true
        }

        let blockedPrefixes = ["advert:", "advert -", "commercial:", "sponsor:", "promo:"]
        if blockedPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return true
        }
        return false
    }

    private func teardownPlayerObservers() {
        if let token = timeObserverToken, let player {
            player.removeTimeObserver(token)
        }
        timeObserverToken = nil
        statusObserver?.invalidate()
        statusObserver = nil
        timeControlObserver?.invalidate()
        timeControlObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if let failedToEndObserver {
            NotificationCenter.default.removeObserver(failedToEndObserver)
        }
        failedToEndObserver = nil
        if let metadataOutput, let current = player?.currentItem {
            current.remove(metadataOutput)
        }
        metadataOutput = nil
        metadataDelegate = nil
    }

    // MARK: - Audio Session & System Integration

    private func configureAudioSession() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            try session.setActive(true)
        } catch {
            errorMessage = "音频会话启动失败：\(error.localizedDescription)"
        }
        #endif
    }

    private func observeSystemEvents() {
        #if os(iOS)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }

            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                        if options.contains(.shouldResume), let player = self.player {
                            self.resumePlayback(on: player)
                        }
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
                return
            }

            if reason == .oldDeviceUnavailable {
                Task { @MainActor in
                    self?.pause()
                }
            }
        }
        #endif
    }

    private func configureRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, self.currentItem != nil, let player = self.player else { return }
                self.resumePlayback(on: player)
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pause()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.togglePlayPause()
            }
            return .success
        }

        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                self?.skip(by: interval)
            }
            return .success
        }

        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                self?.skip(by: -interval)
            }
            return .success
        }

        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in
                self?.seek(to: positionEvent.positionTime)
            }
            return .success
        }

        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                _ = self?.playNextInQueue()
            }
            return .success
        }

        updateRemoteCommandAvailability()
    }

    private func updateRemoteCommandAvailability() {
        let center = MPRemoteCommandCenter.shared()
        let isPodcast = currentItem.map { !$0.isLive } ?? false
        center.skipForwardCommand.isEnabled = isPodcast
        center.skipBackwardCommand.isEnabled = isPodcast
        center.changePlaybackPositionCommand.isEnabled = isPodcast
        center.nextTrackCommand.isEnabled = !podcastQueue.isEmpty
    }

    // MARK: - Cover

    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var artworkLoading: Task<Void, Never>?
    private var podcastCoverObserver: AnyCancellable?

    /// Asks Apple Music once for each new track. The answer is kept under the track's name,
    /// so one that comes after the track has changed does not show.
    private func lookUpCover(ofTrack title: String, stationID: UUID) {
        Task {
            guard let url = await FavoriteTrackStore.shared.lookUpInAppleMusic(rawTitle: title)?.coverURL else { return }
            TrackHistoryStore.shared.setArtwork(url, title: title, stationID: stationID)
            updateCover()
        }
    }

    private func updateCover() {
        let cover = currentItem.map { item in
            Cover.playing(
                item,
                track: currentTrackTitle.flatMap(FavoriteTrackStore.shared.appleMusicLookup(for:)),
                podcastImage: PodcastCoverStore.shared.url(for: item.subscriptionID)
            )
        }
        guard cover != currentCover else { return }
        currentCover = cover

        // The lock screen gets the tile at once and the picture when it has loaded, as the mini bar does.
        artworkLoading?.cancel()
        nowPlayingArtwork = cover.flatMap { CoverTileView.image(of: $0.tile) }.map(Self.artwork)
        updateNowPlayingInfo()
        guard let url = cover?.imageURL else { return }
        artworkLoading = Task {
            guard let image = await CoverImageLoader.shared.image(for: url), !Task.isCancelled else { return }
            nowPlayingArtwork = Self.artwork(image)
            updateNowPlayingInfo()
        }
    }

    /// Not on the main actor: the system asks for the picture on a thread of its own.
    private nonisolated static func artwork(_ image: CGImage) -> MPMediaItemArtwork {
        #if os(iOS)
        let image = UIImage(cgImage: image)
        #else
        let image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        #endif
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func updateNowPlayingInfo() {
        guard let currentItem else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let activeRate: Double = isPlaying ? Double(currentItem.isLive ? 1.0 : playbackRate) : 0.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentItem.isLive ? (currentTrackTitle ?? currentItem.title) : currentItem.title,
            MPMediaItemPropertyArtist: currentItem.isLive ? currentItem.title : currentItem.subtitle,
            MPNowPlayingInfoPropertyPlaybackRate: activeRate,
            MPNowPlayingInfoPropertyIsLiveStream: currentItem.isLive
        ]
        if let nowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = nowPlayingArtwork
        }

        if !currentItem.isLive {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
            if duration > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = duration
            }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

private final class StreamMetadataDelegate: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private let onTrackTitle: (String) -> Void

    init(onTrackTitle: @escaping (String) -> Void) {
        self.onTrackTitle = onTrackTitle
    }

    func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        for group in groups {
            let items = group.items
            Task {
                if let final = await Self.extractTrackTitle(from: items), !final.isEmpty {
                    self.onTrackTitle(final)
                }
            }
        }
    }

    static func extractTrackTitle(from items: [AVMetadataItem]) async -> String? {
        var titlePart: String?
        var artistPart: String?

        for item in items {
            guard isTrackMetadataItem(item) else { continue }
            guard let decoded = await extractCleanString(from: item),
                  !isGarbageOrEncodedBlob(decoded) else {
                continue
            }

            if item.commonKey == .commonKeyArtist ||
                identifierMatches(item, keys: ["tpe1", "artist"]) {
                artistPart = decoded
            } else if titlePart == nil {
                titlePart = decoded
            }
        }

        if let artist = artistPart, let title = titlePart {
            return title.contains(artist) ? title : "\(artist) - \(title)"
        }
        return titlePart ?? artistPart
    }

    /// 严格只接受曲目/标题/演奏者字段，过滤掉 PRIV/GEOB/APIC/广告追踪等私有数据帧
    private static func isTrackMetadataItem(_ item: AVMetadataItem) -> Bool {
        if item.commonKey == .commonKeyTitle || item.commonKey == .commonKeyArtist {
            return true
        }

        let idRaw = (item.identifier?.rawValue ?? "").lowercased()
        let keyRaw = (item.key as? String)?.lowercased() ?? ""

        let blockedFragments = [
            "priv", "geob", "apic", "wxxx", "adswizz", "triton", "scte",
            "timestamp", "duration", "trackid", "guid", "url", "image", "owner",
            "com.apple.streaming", "encoder", "comment", "genre", "album"
        ]
        if blockedFragments.contains(where: { idRaw.contains($0) || keyRaw.contains($0) }) {
            return false
        }

        let allowedFragments = ["streamtitle", "tit2", "tpe1", "title", "artist", "song"]
        return allowedFragments.contains(where: { idRaw.contains($0) || keyRaw.contains($0) })
    }

    private static func identifierMatches(_ item: AVMetadataItem, keys: [String]) -> Bool {
        let idRaw = (item.identifier?.rawValue ?? "").lowercased()
        let keyRaw = (item.key as? String)?.lowercased() ?? ""
        return keys.contains { idRaw.contains($0) || keyRaw.contains($0) }
    }

    private static func extractCleanString(from item: AVMetadataItem) async -> String? {
        if let stringValue = try? await item.load(.stringValue) {
            return cleanAndFixMojibake(stringValue)
        }

        if let rawData = try? await item.load(.dataValue), !rawData.isEmpty {
            let trimmedData = rawData.prefix { $0 != 0 }
            if let utf8 = String(data: trimmedData, encoding: .utf8) {
                return cleanAndFixMojibake(utf8)
            }
            if let cp1252 = String(data: trimmedData, encoding: .windowsCP1252) {
                return cleanAndFixMojibake(cp1252)
            }
            if let latin1 = String(data: trimmedData, encoding: .isoLatin1) {
                return cleanAndFixMojibake(latin1)
            }
        }

        return nil
    }

    private static func cleanAndFixMojibake(_ raw: String) -> String? {
        var text = raw
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 修复常见的 UTF-8 被误读为 Latin-1 / Windows-1252 的乱码（如 DvoÅ™Ã¡k、â€™、FaurÃ©）
        let mojibakeMarkers = ["Ã", "Å", "Â", "â€", "ï»¿", "Ð", "Ñ"]
        if mojibakeMarkers.contains(where: { text.contains($0) }) {
            if let latin1Data = text.data(using: .isoLatin1),
               let repaired = String(data: latin1Data, encoding: .utf8),
               !repaired.contains("\u{FFFD}") {
                text = repaired
            } else if let cp1252Data = text.data(using: .windowsCP1252),
                      let repaired = String(data: cp1252Data, encoding: .utf8),
                      !repaired.contains("\u{FFFD}") {
                text = repaired
            }
        }

        let entities: [(String, String)] = [
            ("&amp;", "&"),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&#039;", "'"),
            ("&quot;", "\""),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", " ")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }

        text = text.unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
            .map(String.init)
            .joined()
            .replacingOccurrences(of: "\u{FFFD}", with: "")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return text.isEmpty ? nil : text
    }

    /// 过滤 Base64 加密/广告追踪串（如 k4Smc3RhdHVz...==）、JSON、URL 和无意义机器码
    private static func isGarbageOrEncodedBlob(_ text: String) -> Bool {
        let lower = text.lowercased()

        // 1. 过滤 URL、JSON、XML、技术键值
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") ||
            lower.hasPrefix("{") || lower.hasPrefix("[") || lower.hasPrefix("<") ||
            lower.contains("adswizz") || lower.contains("streamurl=") ||
            lower.contains("amgtrack") || lower.contains("com.global") {
            return true
        }

        // 2. 过滤 Classic FM / Global Player 等推送的 Base64 串（通常无空格、以 = 结尾或超长字母数字混合）
        let compact = text.replacingOccurrences(of: " ", with: "")
        let hasSpaces = text.contains(" ")

        if !hasSpaces && compact.count >= 24 {
            let base64Chars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=_-")
            let isBase64Like = compact.unicodeScalars.allSatisfy { base64Chars.contains($0) }
            if isBase64Like || compact.hasSuffix("=") || compact.count >= 36 {
                return true
            }
        }

        // 3. 任何以 "==" 结尾且几乎没有正常分词的长串
        if text.hasSuffix("==") && compact.count >= 20 {
            return true
        }

        // 4. 忽略包含超过 40 个连续非空字符的长 token（正常作曲家/曲名单词不会这么长）
        if text.split(separator: " ").contains(where: { $0.count >= 40 }) {
            return true
        }

        // 5. 过滤几乎没有字母或汉字的纯数字/符号串
        let lettersCount = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        if lettersCount < 2 {
            return true
        }

        return false
    }
}
