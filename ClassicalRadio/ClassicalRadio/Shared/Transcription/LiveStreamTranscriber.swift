import Foundation
import Speech
import AudioToolbox
import AVFoundation
import Combine

/// 音视频与语音识别解耦的实时转写引擎：
/// - 播客模式：下载缓存音频并用 AVAudioFile 按 AVPlayer 精确时间点（currentTime）实时送帧，绝不从 00:00 重复刷屏；
/// - 直播电台模式：解码 MP3/AAC 或 HLS 直播流送帧；
/// - 内置看门狗超时检测 + 42 秒主动无感轮换（规避苹果 60 秒任务上限）+ 历史记录前缀/相似度去重。
@MainActor
final class LiveStreamTranscriber: ObservableObject {
    @Published var isActive = false
    @Published var currentSentence: String = ""
    @Published var previousSentence: String = ""
    @Published var history: [SubtitleHistoryItem] = []
    @Published var isUsingOnDevice = false
    @Published private(set) var healthState: TranscriberHealthState = .idle
    @Published private(set) var statusMessage: String?
    @Published private(set) var needsSpeechSettingsAccess = false
    @Published var needsDictation = false
    @Published var selectedLanguage: SpeechLanguage = .english

    static let defaultLiveDelaySeconds = 10.0

    private static let liveDelaysKey = "live_subtitle_delays_v3"
    private static let liveDelayRange = 0.0...25.0
    static let liveDelayStep = 0.5

    /// Live radio only: how many seconds after recognition a caption shows. Recognition hears the station
    /// before the player plays it, by a time that differs from station to station, so each keeps its own.
    @Published private(set) var liveDelaySeconds = 0.0
    /// Set when captions start on a station whose delay the user never set, until the player can tell its own.
    var awaitsFirstLiveDelay = false

    var liveDelayText: String {
        String(format: "%.1fs", liveDelaySeconds)
    }

    var canDecreaseLiveDelay: Bool { liveDelaySeconds > Self.liveDelayRange.lowerBound }
    var canIncreaseLiveDelay: Bool { liveDelaySeconds < Self.liveDelayRange.upperBound }
    @Published var livePendingQueueCount: Int = 0

    var transcriptText: String { currentSentence }

    /// Podcast lines recognised ahead of playback, upcoming ones included. Empty in every other mode.
    @Published var lookAheadCues: [TranscriptCue] = []
    /// Nil unless captions come from recognising ahead.
    @Published var lookAheadPlayhead: LookAheadPlayhead?

    /// 由 AudioPlayerManager 注入，用于读取当前播放时间、倍速与播放状态
    var playbackTimeProvider: (() -> Double)?
    var playbackPlayingProvider: (() -> Bool)?
    /// 仅电台直播使用：向 Speech 识别器提供当前曲目/电台专有名词词表，减少作曲家与乐团名谐音误识
    var liveContextualHintsProvider: (() -> [String])?
    /// 仅电台直播使用：读取 AVPlayer 当前直播缓冲秒数（仅作参考提示）
    var livePlaybackBufferDelayProvider: (() -> Double?)?
    /// 仅 HLS 电台直播使用：读取 AVPlayer 此刻播到哪里，识别那一路据此对齐
    var liveHLSPlayerPointProvider: (() -> HLSPlayerPoint?)?

    /// Called when recognition needs the audio of the current episode in `PodcastAudioCache`.
    var onPodcastAudioNeeded: (() -> Void)?

    var currentURL: URL?
    var currentIsLive = false
    var isPausedForPlayback = false

    var recognitionTask: SFSpeechRecognitionTask?
    var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?

    // 直播模式网络流
    var streamTask: URLSessionDataTask?
    var streamSession: URLSession?
    var streamDecoder: StreamAudioDecoder?
    var hlsStream: HLSAudioStream?
    var hlsPosition: HLSAudioStream.Position?
    /// Stations that serve HLS from a URL without the .m3u8 extension.
    var detectedHLSURLs: Set<URL> = []

    // 播客模式本地缓存 + 精准时间同步读取器
    var podcastDownloadObserver: AnyCancellable?
    var podcastFeeder: SyncedPodcastAudioFeeder?
    var lookAheadSession: LookAheadSession?
    /// Set once recognising ahead turned out not to work for what is playing. Cleared by `stop`.
    var podcastUsesRealTime = false

    // 健康检查与轮换定时器
    var watchdogTimer: Timer?
    var sessionStartedAt = Date.distantPast
    var lastSpeechActivityAt = Date.distantPast
    var lastPartialChangeAt = Date.distantPast
    var lastAudioFeedAt = Date.distantPast
    var consecutiveErrorCount = 0

    // 防串句版本号 & 节流/自然停顿切分
    var sessionGeneration = UUID()
    var pendingRawText = ""
    /// Playback time at which the sentence being shown began.
    var activeSentenceAnchorTime: Double?
    var lastDisplayUpdate = Date.distantPast
    var throttleWorkItem: DispatchWorkItem?
    var pauseCommitWorkItem: DispatchWorkItem?
    var restartWorkItem: DispatchWorkItem?

    // 仅电台直播：延迟显示补偿队列 & 单任务已提交段计数（防止 partialResults 反复刷屏）
    struct PendingLiveCaption {
        let text: String
        let shouldArchive: Bool
        let recognizedAt: Date
        let stationSessionID: UUID
    }
    var liveStationSessionID = UUID()
    var liveDisplayQueue: [PendingLiveCaption] = []
    var liveDisplayTimer: Timer?
    var liveCommittedSegmentCount = 0
    var liveLastCommittedNormalizedInTask = ""
    var livePendingLatestRaw = ""
    var liveLastEnqueuedDisplayText = ""

    let partialUpdateInterval: TimeInterval = 0.30
    let livePartialUpdateInterval: TimeInterval = 0.55
    let naturalPauseCommitInterval: TimeInterval = 1.8
    let proactiveRotateSeconds: TimeInterval = 42.0
    let stallThresholdSeconds: TimeInterval = 10.0
    let liveMusicQuietThresholdSeconds: TimeInterval = 6.5
    let maxCardLength = 120
    let maxLiveCardLength = 88

    static let classicalContextualVocabulary: [String] = [
        "WQXR", "Radio Swiss Classic", "Classic FM", "Carnegie Hall", "Metropolitan Opera", "Juilliard",
        "New York Philharmonic", "Berlin Philharmonic", "Vienna Philharmonic", "London Symphony Orchestra",
        "Mozart", "Beethoven", "Bach", "Chopin", "Debussy", "Tchaikovsky", "Rachmaninoff", "Dvořák",
        "Brahms", "Mahler", "Vivaldi", "Handel", "Schubert", "Schumann", "Mendelssohn", "Ravel",
        "Stravinsky", "Sibelius", "Shostakovich", "Prokofiev", "Haydn", "Liszt", "Verdi", "Puccini",
        "Wagner", "Elgar", "Fauré", "Saint-Saëns", "Berlioz", "Bartók", "Copland", "Gershwin",
        "Symphony", "Concerto", "Sonata", "Quartet", "Nocturne", "Prelude", "Overture", "Adagio",
        "Allegro", "Andante", "Scherzo", "Opus", "Conductor", "Soprano", "Baritone", "Violinist", "Pianist"
    ]

    // MARK: - 公开控制 API

    func toggle(for url: URL?, isLive: Bool) {
        if isActive {
            stop(clearHistory: false)
        } else if let url {
            start(url: url, isLive: isLive, clearHistory: false)
        }
    }

    func retry() {
        guard let url = currentURL else { return }
        consecutiveErrorCount = 0
        start(url: url, isLive: currentIsLive, clearHistory: false)
    }

    func restartIfActive(url: URL?, isLive: Bool) {
        guard isActive else { return }
        stop(clearHistory: true)
        if let url {
            start(url: url, isLive: isLive, clearHistory: true)
        }
    }

    func adjustLiveDelay(by delta: Double) {
        setLiveDelay(liveDelaySeconds + delta)
        flushMaturedLiveCaptions()
    }

    /// Works the delay out for the station that is playing. Returns false when the player cannot tell yet.
    @discardableResult
    func autoCalibrateLiveDelay() -> Bool {
        guard let url = currentURL, currentIsLive else { return false }
        if isHLSStream(url) {
            // The HLS stream runs a fixed time ahead of the player, so lining it up again is the calibration.
            setLiveDelay(Self.defaultLiveDelaySeconds)
            hlsPosition = nil
            resetForSeekOrRateChange()
            return true
        }
        guard let delay = Self.liveDelay(forBuffer: livePlaybackBufferDelayProvider?() ?? nil) else { return false }
        setLiveDelay(delay)
        flushMaturedLiveCaptions()
        return true
    }

    /// Does what the automatic button does, once, for a station whose delay the user never set.
    /// The result is not saved: the next time the station is measured again.
    func calibrateFirstLiveDelayIfNeeded() {
        // Audio has arrived by then, so a station that turned out to serve HLS is known as one.
        guard awaitsFirstLiveDelay, healthState.isListening, let url = currentURL else { return }
        if isHLSStream(url) {
            // The default is the lead its stream was started with.
            awaitsFirstLiveDelay = false
            return
        }
        guard let delay = Self.liveDelay(forBuffer: livePlaybackBufferDelayProvider?() ?? nil) else { return }
        setLiveDelay(delay, isUsersChoice: false)
    }

    /// The delay for a station the player has buffered this far ahead. Nil when the player cannot tell yet.
    nonisolated static func liveDelay(forBuffer buffer: Double?) -> Double? {
        guard let buffer, buffer.isFinite, buffer >= 1.0 else { return nil }
        return min(22.0, max(2.0, buffer + 1.0))
    }

    private func setLiveDelay(_ seconds: Double, isUsersChoice: Bool = true) {
        let stepped = (seconds / Self.liveDelayStep).rounded() * Self.liveDelayStep
        liveDelaySeconds = min(Self.liveDelayRange.upperBound, max(Self.liveDelayRange.lowerBound, stepped))
        awaitsFirstLiveDelay = false
        guard isUsersChoice, let url = currentURL else { return }
        var delays = UserDefaults.standard.dictionary(forKey: Self.liveDelaysKey) as? [String: Double] ?? [:]
        delays[url.absoluteString] = liveDelaySeconds
        UserDefaults.standard.set(delays, forKey: Self.liveDelaysKey)
    }

    /// 音频暂停时挂起识别管线并更新健康状态，不消耗多余识别额度
    func handlePlaybackPaused() {
        guard isActive else { return }
        isPausedForPlayback = true
        if lookAheadSession != nil {
            refreshLookAhead()
            return
        }
        hlsPosition = nil
        if currentIsLive {
            clearLiveDisplayQueue()
        } else {
            commitCurrentSentenceIfNeeded()
        }
        teardownActiveRecognitionPipeline(keepActiveFlag: true)
        updateHealth(.paused)
    }

    /// 音频恢复播放时从当前最新时间戳重建识别任务，清空旧缓冲
    func handlePlaybackResumed() {
        guard isActive, isPausedForPlayback, let url = currentURL else { return }
        isPausedForPlayback = false
        if lookAheadSession != nil {
            refreshLookAhead()
            return
        }
        clearTransientSentences()
        beginRecognitionPipeline(url: url, isLive: currentIsLive)
    }

    /// 跳转进度、重听 5 秒或切换语速时，强制清理旧识别任务与旧句并从新位置重建
    func resetForSeekOrRateChange() {
        guard isActive, let url = currentURL else { return }
        // Lines recognised ahead are placed by their time in the episode, which a jump or a new speed leaves alone.
        if lookAheadSession != nil {
            refreshLookAhead()
            return
        }
        commitCurrentSentenceIfNeeded()
        clearTransientSentences()
        teardownActiveRecognitionPipeline(keepActiveFlag: true)

        if playbackPlayingProvider?() == false {
            isPausedForPlayback = true
            updateHealth(.paused)
        } else {
            isPausedForPlayback = false
            beginRecognitionPipeline(url: url, isLive: currentIsLive)
        }
    }

    func start(url: URL, isLive: Bool, clearHistory: Bool = false) {
        stop(clearHistory: clearHistory)
        currentURL = url
        currentIsLive = isLive
        consecutiveErrorCount = 0
        hlsPosition = nil
        if isLive {
            liveStationSessionID = UUID()
            let delays = UserDefaults.standard.dictionary(forKey: Self.liveDelaysKey) as? [String: Double]
            let saved = delays?[url.absoluteString]
            liveDelaySeconds = saved ?? Self.defaultLiveDelaySeconds
            awaitsFirstLiveDelay = saved == nil
        }

        isActive = true
        needsSpeechSettingsAccess = false
        needsDictation = false
        let gen = sessionGeneration
        let currentStatus = SFSpeechRecognizer.authorizationStatus()

        switch currentStatus {
        case .authorized:
            if playbackPlayingProvider?() == false {
                isPausedForPlayback = true
                updateHealth(.paused)
            } else {
                isPausedForPlayback = false
                beginRecognitionPipeline(url: url, isLive: isLive)
            }
            return
        case .notDetermined:
            updateHealth(.preparing("正在请求系统语音识别权限…"))
        case .denied, .restricted:
            updateHealth(.preparing("正在检查语音识别授权状态…"))
        @unknown default:
            updateHealth(.preparing("正在请求系统语音识别权限…"))
        }

        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            Task { @MainActor in
                guard let self, self.isActive, self.sessionGeneration == gen else { return }
                switch authStatus {
                case .authorized:
                    self.needsSpeechSettingsAccess = false
                    if self.playbackPlayingProvider?() == false {
                        self.isPausedForPlayback = true
                        self.updateHealth(.paused)
                    } else {
                        self.isPausedForPlayback = false
                        self.beginRecognitionPipeline(url: url, isLive: isLive)
                    }
                case .denied:
                    self.isActive = false
                    self.needsSpeechSettingsAccess = true
                    self.updateHealth(.interrupted("未授权语音识别，请点击「打开系统设置」在隐私与安全性中允许本 App，然后点「重试」。"))
                case .restricted:
                    self.isActive = false
                    self.needsSpeechSettingsAccess = true
                    self.updateHealth(.interrupted("当前设备限制使用语音识别功能，请检查系统隐私设置。"))
                case .notDetermined:
                    self.isActive = false
                    self.needsSpeechSettingsAccess = false
                    self.updateHealth(.interrupted("语音识别权限尚未确认，请点击「重试」再次发起授权请求。"))
                @unknown default:
                    self.isActive = false
                    self.needsSpeechSettingsAccess = true
                    self.updateHealth(.interrupted("语音识别当前不可用，请检查系统设置。"))
                }
            }
        }
    }

    func stop(clearHistory: Bool = false) {
        isActive = false
        isPausedForPlayback = false
        awaitsFirstLiveDelay = false
        needsDictation = false
        liveStationSessionID = UUID()
        clearLiveDisplayQueue()
        teardownActiveRecognitionPipeline(keepActiveFlag: false)
        endLookAhead()
        podcastUsesRealTime = false
        clearTransientSentences()
        updateHealth(.idle)

        if clearHistory {
            history.removeAll()
        }
    }

    // MARK: - 管线构建（播客本地缓存同步 vs 电台实时流）

    func beginRecognitionPipeline(url: URL, isLive: Bool) {
        teardownActiveRecognitionPipeline(keepActiveFlag: true)

        if isLive {
            startSpeechTaskWithLiveStream(url: url)
        } else {
            prepareCachedPodcastAndStart(url: url)
        }
    }

    func clearTransientSentences() {
        pendingRawText = ""
        currentSentence = ""
        previousSentence = ""
        activeSentenceAnchorTime = playbackTimeProvider?()
    }

    func updateHealth(_ state: TranscriberHealthState) {
        healthState = state
        statusMessage = state.detailText ?? state.badgeTitle
    }
}
