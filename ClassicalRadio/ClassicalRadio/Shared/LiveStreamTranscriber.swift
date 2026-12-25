import Foundation
import Speech
import AudioToolbox
import AVFoundation
import Combine

enum SpeechLanguage: String, CaseIterable, Identifiable {
    case englishUK = "en-GB"
    case english = "en-US"
    case chinese = "zh-CN"
    case german = "de-DE"
    case french = "fr-FR"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .englishUK: return "英语 (UK)"
        case .english: return "英语 (US)"
        case .chinese: return "中文"
        case .german: return "德语"
        case .french: return "法语"
        }
    }

    var localeLanguageCode: String {
        switch self {
        case .englishUK, .english: return "en"
        case .chinese: return "zh-Hans"
        case .german: return "de"
        case .french: return "fr"
        }
    }
}

enum TranscriberHealthState: Equatable {
    case idle
    case preparing(String)
    case listening(onDevice: Bool)
    case paused
    case silenceOrMusic
    case stalled(String)
    case interrupted(String)

    var badgeTitle: String {
        switch self {
        case .idle:
            return "未开启"
        case .preparing(let text):
            return text
        case .listening(let onDevice):
            return onDevice ? "设备端实时识别中" : "实时识别中"
        case .paused:
            return "已暂停"
        case .silenceOrMusic:
            return "音乐播放中 · 暂无口播"
        case .stalled:
            return "识别无响应 · 正在恢复"
        case .interrupted:
            return "识别中断 · 可重试"
        }
    }

    var detailText: String? {
        switch self {
        case .idle, .listening, .paused:
            return nil
        case .preparing(let msg):
            return msg
        case .silenceOrMusic:
            return "当前为纯音乐或停顿阶段，主持人开始讲话时会自动显示字幕。"
        case .stalled(let msg):
            return msg
        case .interrupted(let msg):
            return msg
        }
    }

    var canRetry: Bool {
        switch self {
        case .stalled, .interrupted:
            return true
        default:
            return false
        }
    }
}

/// 音视频与语音识别解耦的实时转写引擎：
/// - 播客模式：下载缓存音频并用 AVAudioFile 按 AVPlayer 精确时间点（currentTime）实时送帧，绝不从 00:00 重复刷屏；
/// - 直播电台模式：解码 MP3/AAC 或 HLS 直播流送帧；
/// - 内置看门狗超时检测 + 42 秒主动无感轮换（规避苹果 60 秒任务上限）+ 历史记录前缀/相似度去重。
@MainActor
final class LiveStreamTranscriber: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var currentSentence: String = ""
    @Published private(set) var previousSentence: String = ""
    @Published private(set) var history: [SubtitleHistoryItem] = []
    @Published private(set) var isUsingOnDevice = false
    @Published private(set) var healthState: TranscriberHealthState = .idle
    @Published private(set) var statusMessage: String?
    @Published private(set) var needsSpeechSettingsAccess = false
    @Published var selectedLanguage: SpeechLanguage = .english

    private static let defaultLiveDelaySeconds = 10.0

    /// 仅电台直播：字幕显示延迟补偿秒数（解决独立流比 AVPlayer 播放抢跑 10~15 秒的问题），支持 UI 实时 -2s / +2s 微调
    @Published var liveDelaySeconds: Double = {
        let saved = UserDefaults.standard.object(forKey: "live_subtitle_delay_seconds_v1") as? Double
        return saved ?? defaultLiveDelaySeconds
    }() {
        didSet {
            let clamped = min(25.0, max(0.0, liveDelaySeconds))
            if clamped != liveDelaySeconds {
                liveDelaySeconds = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: "live_subtitle_delay_seconds_v1")
        }
    }
    @Published private(set) var livePendingQueueCount: Int = 0

    var transcriptText: String { currentSentence }

    /// 由 AudioPlayerManager 注入，用于读取当前播放时间、倍速与播放状态
    var playbackTimeProvider: (() -> Double)?
    var playbackPlayingProvider: (() -> Bool)?
    /// 仅电台直播使用：向 Speech 识别器提供当前曲目/电台专有名词词表，减少作曲家与乐团名谐音误识
    var liveContextualHintsProvider: (() -> [String])?
    /// 仅电台直播使用：读取 AVPlayer 当前直播缓冲秒数（仅作参考提示）
    var livePlaybackBufferDelayProvider: (() -> Double?)?

    private var currentURL: URL?
    private var currentIsLive = false
    private var isPausedForPlayback = false

    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?

    // 直播模式网络流
    private var streamTask: URLSessionDataTask?
    private var streamSession: URLSession?
    private var streamDecoder: StreamAudioDecoder?
    private var hlsStream: HLSAudioStream?
    private var hlsPosition: HLSAudioStream.Position?
    /// Stations that serve HLS from a URL without the .m3u8 extension.
    private var detectedHLSURLs: Set<URL> = []

    // 播客模式本地缓存 + 精准时间同步读取器
    private var downloadTask: URLSessionDownloadTask?
    private var downloadSession: URLSession?
    private var cachedLocalFiles: [URL: URL] = [:]
    private var podcastFeeder: SyncedPodcastAudioFeeder?

    // 健康检查与轮换定时器
    private var watchdogTimer: Timer?
    private var sessionStartedAt = Date.distantPast
    private var lastSpeechActivityAt = Date.distantPast
    private var lastPartialChangeAt = Date.distantPast
    private var lastAudioFeedAt = Date.distantPast
    private var consecutiveErrorCount = 0

    // 防串句版本号 & 节流/自然停顿切分
    private var sessionGeneration = UUID()
    private var pendingRawText = ""
    private var activeSentenceAnchorTime: Double?
    private var lastDisplayUpdate = Date.distantPast
    private var throttleWorkItem: DispatchWorkItem?
    private var pauseCommitWorkItem: DispatchWorkItem?
    private var restartWorkItem: DispatchWorkItem?

    // 仅电台直播：延迟显示补偿队列 & 单任务已提交段计数（防止 partialResults 反复刷屏）
    private struct PendingLiveCaption {
        let text: String
        let shouldArchive: Bool
        let recognizedAt: Date
        let stationSessionID: UUID
    }
    private var liveStationSessionID = UUID()
    private var liveDisplayQueue: [PendingLiveCaption] = []
    private var liveDisplayTimer: Timer?
    private var liveCommittedSegmentCount = 0
    private var liveLastCommittedNormalizedInTask = ""
    private var livePendingLatestRaw = ""
    private var liveLastEnqueuedDisplayText = ""

    private let partialUpdateInterval: TimeInterval = 0.30
    private let livePartialUpdateInterval: TimeInterval = 0.55
    private let naturalPauseCommitInterval: TimeInterval = 1.8
    private let proactiveRotateSeconds: TimeInterval = 42.0
    private let stallThresholdSeconds: TimeInterval = 10.0
    private let liveMusicQuietThresholdSeconds: TimeInterval = 6.5
    private let maxCardLength = 120
    private let maxLiveCardLength = 88

    private static let classicalContextualVocabulary: [String] = [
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
        liveDelaySeconds = min(25.0, max(0.0, (liveDelaySeconds + delta).rounded()))
        flushMaturedLiveCaptions()
    }

    func autoCalibrateLiveDelay() {
        // The HLS stream already runs a fixed time ahead of the player.
        let isHLS = currentURL.map(isHLSStream) ?? false
        if !isHLS, let buffer = livePlaybackBufferDelayProvider?() ?? nil, buffer.isFinite, buffer >= 1.0 {
            liveDelaySeconds = min(22.0, max(2.0, (buffer + 1.0).rounded()))
        } else {
            liveDelaySeconds = Self.defaultLiveDelaySeconds
        }
        flushMaturedLiveCaptions()
    }

    /// 音频暂停时挂起识别管线并更新健康状态，不消耗多余识别额度
    func handlePlaybackPaused() {
        guard isActive else { return }
        isPausedForPlayback = true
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
        clearTransientSentences()
        beginRecognitionPipeline(url: url, isLive: currentIsLive)
    }

    /// 跳转进度、重听 5 秒或切换语速时，强制清理旧识别任务与旧句并从新位置重建
    func resetForSeekOrRateChange() {
        guard isActive, let url = currentURL else { return }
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

    func clearHistory() {
        history.removeAll()
        clearTransientSentences()
    }

    func start(url: URL, isLive: Bool, clearHistory: Bool = false) {
        stop(clearHistory: clearHistory)
        currentURL = url
        currentIsLive = isLive
        consecutiveErrorCount = 0
        hlsPosition = nil
        if isLive {
            liveStationSessionID = UUID()
            // 仅在首次未保存用户偏好时，参考 AVPlayer 直播缓冲自动初始化延迟
            if !isHLSStream(url),
               UserDefaults.standard.object(forKey: "live_subtitle_delay_seconds_v1") == nil,
               let buffer = livePlaybackBufferDelayProvider?() ?? nil, buffer >= 2.0 {
                liveDelaySeconds = min(20.0, max(4.0, (buffer + 1.0).rounded()))
            }
        }

        isActive = true
        needsSpeechSettingsAccess = false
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
        liveStationSessionID = UUID()
        clearLiveDisplayQueue()
        teardownActiveRecognitionPipeline(keepActiveFlag: false)
        cancelDownloadTask()
        clearTransientSentences()
        updateHealth(.idle)

        if clearHistory {
            history.removeAll()
        }
    }

    // MARK: - 管线构建（播客本地缓存同步 vs 电台实时流）

    private func beginRecognitionPipeline(url: URL, isLive: Bool) {
        teardownActiveRecognitionPipeline(keepActiveFlag: true)

        if isLive {
            startSpeechTaskWithLiveStream(url: url)
        } else {
            prepareCachedPodcastAndStart(url: url)
        }
    }

    private func prepareCachedPodcastAndStart(url: URL) {
        if let localURL = cachedLocalFiles[url], FileManager.default.fileExists(atPath: localURL.path) {
            startSpeechTaskWithPodcastFile(localURL: localURL, remoteURL: url)
            return
        }

        let gen = UUID()
        sessionGeneration = gen
        updateHealth(.preparing("正在缓冲播客音频以同步时间轴…"))

        cancelDownloadTask()

        let delegate = PodcastDownloadDelegate(
            onProgress: { [weak self] fraction in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    let percent = Int((fraction * 100).rounded())
                    self.updateHealth(.preparing("正在缓冲同步音频 (\(percent)%)…"))
                }
            },
            onFinished: { [weak self] tempURL in
                let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
                let hash = Self.stableFilenameHash(url.absoluteString)
                let cacheDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ClassicalRadioSpeechCache", isDirectory: true)
                try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
                let destination = cacheDir.appendingPathComponent("\(hash).\(ext)")
                try? FileManager.default.removeItem(at: destination)
                do {
                    try FileManager.default.moveItem(at: tempURL, to: destination)
                    Task { @MainActor in
                        guard let self, self.isActive, self.sessionGeneration == gen else { return }
                        self.cachedLocalFiles[url] = destination
                        if self.playbackPlayingProvider?() == false {
                            self.isPausedForPlayback = true
                            self.updateHealth(.paused)
                        } else {
                            self.startSpeechTaskWithPodcastFile(localURL: destination, remoteURL: url)
                        }
                    }
                } catch {
                    Task { @MainActor in
                        guard let self, self.isActive, self.sessionGeneration == gen else { return }
                        self.updateHealth(.interrupted("缓存播客音频失败：\(error.localizedDescription)"))
                    }
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.updateHealth(.interrupted("缓冲播客音频失败：\(message)"))
                }
            }
        )

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        downloadSession = session

        var req = URLRequest(url: url)
        req.setValue("ClassicalRadio/1.0 (iOS; macOS)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        downloadTask = task
        task.resume()
    }

    private func startSpeechTaskWithPodcastFile(localURL: URL, remoteURL: URL) {
        guard let (request, gen) = createRecognitionTask(restartHandler: { [weak self] in
            self?.rotateOrRecoverRecognition()
        }) else { return }

        let currentTime = playbackTimeProvider?() ?? 0
        // 提前约 0.7 秒读取音频送给 Speech，抵消识别计算延迟，让字幕正好跟耳朵听到的同步
        let leadSeconds = 0.7

        let feeder = SyncedPodcastAudioFeeder(
            fileURL: localURL,
            initialTime: currentTime + leadSeconds,
            leadSeconds: leadSeconds,
            currentTimeProvider: { [weak self] in
                await MainActor.run {
                    self?.playbackTimeProvider?() ?? 0
                }
            },
            isPlayingProvider: { [weak self] in
                await MainActor.run {
                    self?.playbackPlayingProvider?() ?? false
                }
            },
            onPCMBuffer: { [weak self, weak request] buffer in
                request?.append(buffer)
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.lastAudioFeedAt = Date()
                }
            },
            onReachedEnd: { [weak self] in
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.commitCurrentSentenceIfNeeded()
                    self.recognitionRequest?.endAudio()
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.updateHealth(.interrupted("读取播客音频失败：\(message)"))
                }
            }
        )

        podcastFeeder = feeder
        feeder.start()
        updateHealth(.listening(onDevice: isUsingOnDevice))
        startWatchdog(generation: gen)
    }

    private func startSpeechTaskWithLiveStream(url: URL) {
        guard let (request, gen) = createRecognitionTask(restartHandler: { [weak self] in
            self?.rotateOrRecoverRecognition()
        }) else { return }

        updateHealth(.preparing(isUsingOnDevice ? "正在连接（设备端识别）…" : "正在连接电台音频流…"))

        let isHLS = isHLSStream(url)
        let hint = isHLS ? kAudioFileAAC_ADTSType : Self.fileTypeHint(for: url)
        var didReceiveAudio = false

        let audioDecoder = StreamAudioDecoder(
            fileTypeHint: hint,
            dropsConnectBurst: !isHLS,
            onPCMBuffer: { [weak self, weak request] pcmBuffer in
                request?.append(pcmBuffer)
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.lastAudioFeedAt = Date()
                }
            },
            onStatus: { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    if !didReceiveAudio {
                        didReceiveAudio = true
                        self.updateHealth(.listening(onDevice: self.isUsingOnDevice))
                    }
                }
            }
        )
        streamDecoder = audioDecoder

        if isHLS {
            startHLSStream(url: url, decoder: audioDecoder, generation: gen)
            startLiveDisplayQueueTimer()
            startWatchdog(generation: gen)
            return
        }

        let sessionDelegate = AudioStreamSessionDelegate(
            onResponse: { [weak self, weak audioDecoder] response in
                if let http = response as? HTTPURLResponse {
                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if contentType.contains("mpegurl") {
                        Task { @MainActor in
                            guard let self, self.isActive, self.sessionGeneration == gen else { return }
                            self.detectedHLSURLs.insert(url)
                            self.rotateOrRecoverRecognition()
                        }
                        return false
                    }
                    if contentType.contains("text/") {
                        Task { @MainActor in
                            guard let self, self.isActive, self.sessionGeneration == gen else { return }
                            self.isActive = false
                            self.teardownActiveRecognitionPipeline(keepActiveFlag: false)
                            self.updateHealth(.interrupted("该地址返回的不是音频流，无法识别字幕。"))
                        }
                        return false
                    }
                    if contentType.contains("aac") {
                        audioDecoder?.updateFileTypeHint(kAudioFileAAC_ADTSType)
                    } else if contentType.contains("mpeg") || contentType.contains("mp3") {
                        audioDecoder?.updateFileTypeHint(kAudioFileMP3Type)
                    }
                }
                return true
            },
            onData: { [weak audioDecoder] data in
                audioDecoder?.appendData(data)
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.handleTaskError(message: message, generation: gen, recoverable: true)
                }
            }
        )

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config, delegate: sessionDelegate, delegateQueue: nil)
        streamSession = session

        var urlRequest = URLRequest(url: url)
        urlRequest.setValue("ClassicalRadio/1.0", forHTTPHeaderField: "User-Agent")
        urlRequest.setValue("0", forHTTPHeaderField: "Icy-MetaData")

        let task = session.dataTask(with: urlRequest)
        streamTask = task
        task.resume()
        startLiveDisplayQueueTimer()
        startWatchdog(generation: gen)
    }

    private func isHLSStream(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8" || detectedHLSURLs.contains(url)
    }

    private func startHLSStream(url: URL, decoder: StreamAudioDecoder, generation gen: UUID) {
        let stream = HLSAudioStream(
            url: url,
            leadSeconds: Self.defaultLiveDelaySeconds,
            resumeAt: hlsPosition,
            onData: { [weak self, weak decoder] data, position in
                decoder?.appendData(data)
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.hlsPosition = position
                }
            },
            onError: { [weak self] error in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.handleTaskError(
                        message: error.localizedDescription,
                        generation: gen,
                        recoverable: error as? HLSError != .unsupportedFormat
                    )
                }
            }
        )
        hlsStream = stream
        stream.start()
    }

    private func createRecognitionTask(
        restartHandler: @escaping () -> Void
    ) -> (SFSpeechAudioBufferRecognitionRequest, UUID)? {
        // 确保同一时间绝对只有一个活跃的 SFSpeechRecognitionTask
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        restartWorkItem?.cancel()
        restartWorkItem = nil

        let gen = UUID()
        sessionGeneration = gen
        sessionStartedAt = Date()
        lastSpeechActivityAt = Date()
        lastPartialChangeAt = Date()
        lastAudioFeedAt = Date()
        pendingRawText = ""
        liveCommittedSegmentCount = 0
        liveLastCommittedNormalizedInTask = ""
        livePendingLatestRaw = ""
        liveLastEnqueuedDisplayText = ""
        activeSentenceAnchorTime = playbackTimeProvider?()

        let locale = Locale(identifier: selectedLanguage.rawValue)
        guard let recognizer = SFSpeechRecognizer(locale: locale) else {
            updateHealth(.interrupted("系统不支持 \(selectedLanguage.label) 语音识别。"))
            return nil
        }
        guard recognizer.isAvailable else {
            updateHealth(.interrupted("\(selectedLanguage.label) 语音识别当前不可用，请检查网络或下载系统语言包。"))
            return nil
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if #available(macOS 13.0, iOS 16.0, *) {
            request.addsPunctuation = true
        }
        // 仅电台直播注入古典乐专有名词与当前曲目上下文，降低作曲家/乐团谐音误识别
        if currentIsLive {
            let dynamicHints = liveContextualHintsProvider?() ?? []
            request.contextualStrings = Array(Set(dynamicHints + Self.classicalContextualVocabulary))
        }
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
            isUsingOnDevice = true
        } else {
            isUsingOnDevice = false
        }

        recognitionRequest = request

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.isActive, self.sessionGeneration == gen else { return }

                if let result {
                    self.consecutiveErrorCount = 0
                    let raw = result.bestTranscription.formattedString
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !raw.isEmpty {
                        self.lastSpeechActivityAt = Date()
                        if self.currentIsLive {
                            self.handleLiveIncomingTranscript(raw, isFinal: result.isFinal)
                        } else {
                            self.handleIncomingTranscript(raw, isFinal: result.isFinal)
                        }
                    }

                    if result.isFinal {
                        if self.currentIsLive {
                            self.commitLiveTrailingSentenceIfNeeded()
                        } else {
                            self.commitCurrentSentenceIfNeeded()
                        }
                        self.scheduleRestart(delay: 0.25, generation: gen, action: restartHandler)
                    }
                }

                if let error {
                    let nsError = error as NSError
                    // 216 / 301 = 主动取消
                    if nsError.code == 216 || nsError.code == 301 {
                        return
                    }
                    // 1110 = 暂时未检测到语音（纯音乐/静音段）
                    if nsError.code == 1110 {
                        if self.currentIsLive {
                            self.commitLiveTrailingSentenceIfNeeded()
                            if self.liveDisplayQueue.isEmpty {
                                self.currentSentence = ""
                                self.updateHealth(.silenceOrMusic)
                            }
                        } else {
                            self.commitCurrentSentenceIfNeeded()
                            self.currentSentence = ""
                            self.updateHealth(.silenceOrMusic)
                        }
                        self.scheduleRestart(delay: 0.6, generation: gen, action: restartHandler)
                    } else {
                        self.handleTaskError(
                            message: error.localizedDescription,
                            generation: gen,
                            recoverable: true
                        )
                    }
                }
            }
        }

        return (request, gen)
    }

    // MARK: - 看门狗与自动安全重建（防止卡死）

    private func startWatchdog(generation gen: UUID) {
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive, !self.isPausedForPlayback, self.sessionGeneration == gen else {
                    return
                }
                guard self.playbackPlayingProvider?() != false else { return }

                let now = Date()
                let sessionAge = now.timeIntervalSince(self.sessionStartedAt)
                let sinceSpeech = now.timeIntervalSince(self.lastSpeechActivityAt)

                // 1. 主动在 42 秒处安全轮换，避免撞到苹果 Speech 框架 60 秒硬超时导致静默卡死
                if sessionAge >= self.proactiveRotateSeconds {
                    if self.currentIsLive {
                        self.commitLiveTrailingSentenceIfNeeded()
                    } else {
                        self.commitCurrentSentenceIfNeeded()
                    }
                    self.rotateOrRecoverRecognition()
                    return
                }

                // 2. 电台直播在纯音乐时段，音频流正常推送但无人声：克制提示“音乐播放中 · 暂无口播”，不误报卡死
                if self.currentIsLive {
                    let sinceAudio = now.timeIntervalSince(self.lastAudioFeedAt)
                    if sinceAudio < 4.5 && sinceSpeech >= self.liveMusicQuietThresholdSeconds {
                        self.commitLiveTrailingSentenceIfNeeded()
                        // 仅当延迟队列也全部播放完毕后才切到纯音乐安静态，避免把尚未播完的延迟字幕提前清空
                        if self.liveDisplayQueue.isEmpty && self.healthState != .silenceOrMusic {
                            self.currentSentence = ""
                            self.updateHealth(.silenceOrMusic)
                        }
                        return
                    }
                    if sinceAudio >= self.stallThresholdSeconds {
                        self.commitLiveTrailingSentenceIfNeeded()
                        self.updateHealth(.stalled("电台音频流暂时中断，正在自动重连识别…"))
                        self.rotateOrRecoverRecognition()
                    }
                    return
                }

                // 3. 播客模式：超过 10 秒没有收到任何新识别结果：标记状态并自动重建任务
                if sinceSpeech >= self.stallThresholdSeconds {
                    self.commitCurrentSentenceIfNeeded()
                    self.updateHealth(.stalled("超过 \(Int(sinceSpeech)) 秒无新语音结果，正在自动重建识别任务…"))
                    self.rotateOrRecoverRecognition()
                }
            }
        }
    }

    private func handleTaskError(message: String, generation gen: UUID, recoverable: Bool) {
        guard isActive, sessionGeneration == gen else { return }
        if currentIsLive {
            commitLiveTrailingSentenceIfNeeded()
        } else {
            commitCurrentSentenceIfNeeded()
        }
        consecutiveErrorCount += 1

        if recoverable && consecutiveErrorCount <= 4 {
            let backoff = min(Double(consecutiveErrorCount) * 1.2, 4.0)
            updateHealth(.stalled("识别中断（\(message)），\(String(format: "%.0f", backoff)) 秒后自动重连…"))
            scheduleRestart(delay: backoff, generation: gen) { [weak self] in
                self?.rotateOrRecoverRecognition()
            }
        } else {
            teardownActiveRecognitionPipeline(keepActiveFlag: true)
            updateHealth(.interrupted("识别已中断：\(message)，请点击“重试”恢复。"))
        }
    }

    private func rotateOrRecoverRecognition() {
        guard isActive, !isPausedForPlayback, let url = currentURL else { return }
        // 轮换时保留已经归档的历史，只清理当前旧任务缓冲，并从最新播放点无缝继续
        teardownActiveRecognitionPipeline(keepActiveFlag: true)
        pendingRawText = ""
        activeSentenceAnchorTime = playbackTimeProvider?()
        beginRecognitionPipeline(url: url, isLive: currentIsLive)
    }

    private func scheduleRestart(delay: TimeInterval, generation gen: UUID, action: @escaping () -> Void) {
        restartWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive, !self.isPausedForPlayback, self.sessionGeneration == gen else {
                    return
                }
                action()
            }
        }
        restartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func teardownActiveRecognitionPipeline(keepActiveFlag: Bool) {
        if keepActiveFlag {
            sessionGeneration = UUID()
        }
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        restartWorkItem?.cancel()
        restartWorkItem = nil
        throttleWorkItem?.cancel()
        throttleWorkItem = nil
        pauseCommitWorkItem?.cancel()
        pauseCommitWorkItem = nil

        podcastFeeder?.stop()
        podcastFeeder = nil

        streamTask?.cancel()
        streamTask = nil
        streamSession?.invalidateAndCancel()
        streamSession = nil
        hlsStream?.stop()
        hlsStream = nil
        streamDecoder?.close()
        streamDecoder = nil

        if !keepActiveFlag {
            liveDisplayTimer?.invalidate()
            liveDisplayTimer = nil
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    // MARK: - 仅电台直播：延迟显示队列与严格防重复入队逻辑

    private func startLiveDisplayQueueTimer() {
        liveDisplayTimer?.invalidate()
        liveDisplayTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.flushMaturedLiveCaptions()
            }
        }
    }

    private func clearLiveDisplayQueue() {
        liveDisplayTimer?.invalidate()
        liveDisplayTimer = nil
        liveDisplayQueue.removeAll()
        livePendingQueueCount = 0
        livePendingLatestRaw = ""
        liveLastEnqueuedDisplayText = ""
    }

    private func enqueueLiveCaption(text: String, shouldArchive: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.isNoiseOrFiller(trimmed, isLive: true) else { return }

        let now = Date()
        let entry = PendingLiveCaption(
            text: trimmed,
            shouldArchive: shouldArchive,
            recognizedAt: now,
            stationSessionID: liveStationSessionID
        )

        if liveDelaySeconds <= 0.1 {
            presentLiveCaption(entry)
            return
        }

        // 若队尾是同属未定稿展示项（非归档）且时间间隔极短，直接覆盖队尾减少冗余跳动
        if !shouldArchive,
           let last = liveDisplayQueue.last,
           !last.shouldArchive,
           now.timeIntervalSince(last.recognizedAt) < livePartialUpdateInterval {
            liveDisplayQueue[liveDisplayQueue.count - 1] = entry
        } else {
            liveDisplayQueue.append(entry)
            if liveDisplayQueue.count > 120 {
                liveDisplayQueue.removeFirst(liveDisplayQueue.count - 120)
            }
        }
        livePendingQueueCount = liveDisplayQueue.count
    }

    private func flushMaturedLiveCaptions() {
        guard isActive, currentIsLive, !isPausedForPlayback else { return }
        let now = Date()
        let delay = max(0.0, liveDelaySeconds)
        var consumedCount = 0

        for entry in liveDisplayQueue {
            guard entry.stationSessionID == liveStationSessionID else {
                consumedCount += 1
                continue
            }
            if now.timeIntervalSince(entry.recognizedAt) >= delay {
                presentLiveCaption(entry)
                consumedCount += 1
            } else {
                break
            }
        }

        if consumedCount > 0 {
            liveDisplayQueue.removeFirst(consumedCount)
            livePendingQueueCount = liveDisplayQueue.count
        }
    }

    private func presentLiveCaption(_ entry: PendingLiveCaption) {
        guard entry.stationSessionID == liveStationSessionID else { return }
        applyCurrentSentence(entry.text)
        if entry.shouldArchive {
            archiveLiveWithStrictDeduplication(entry.text)
        }
    }

    /// 仅电台直播使用：
    /// 1. 严禁把 partialResults 反复循环写入 history；
    /// 2. 通过 liveCommittedSegmentCount 精确记录已提交段数，每段完成时仅入队归档一次；
    /// 3. 所有展示与归档统一走延迟队列（liveDisplayQueue），消除比耳朵快 10~15 秒的抢跑。
    private func handleLiveIncomingTranscript(_ raw: String, isFinal: Bool) {
        if raw != pendingRawText {
            lastPartialChangeAt = Date()
        }
        pendingRawText = raw

        let segments = Self.splitIntoReadableSegments(
            raw,
            maxLength: maxLiveCardLength,
            splitOnClausePunctuation: true
        ).filter { !Self.isNoiseOrFiller($0, isLive: true) }
        guard let latest = segments.last else { return }

        // 仅提交“刚刚结束的新段落”（下标从 liveCommittedSegmentCount 到 segments.count - 2），绝不回头重扫旧段落！
        if segments.count > liveCommittedSegmentCount + 1 {
            let startIdx = liveCommittedSegmentCount
            let endIdx = segments.count - 1
            for idx in startIdx..<endIdx {
                let completed = segments[idx]
                let norm = Self.normalizeForComparison(completed)
                if !norm.isEmpty && norm != liveLastCommittedNormalizedInTask {
                    liveLastCommittedNormalizedInTask = norm
                    enqueueLiveCaption(text: completed, shouldArchive: true)
                }
            }
            liveCommittedSegmentCount = endIdx
        }

        livePendingLatestRaw = latest
        let endedWithPunctuation = latest.last.map { ".?!。？！".contains($0) } ?? false

        if isFinal || endedWithPunctuation {
            throttleWorkItem?.cancel()
            throttleWorkItem = nil
            pauseCommitWorkItem?.cancel()
            pauseCommitWorkItem = nil

            let norm = Self.normalizeForComparison(latest)
            if !norm.isEmpty && norm != liveLastCommittedNormalizedInTask {
                liveLastCommittedNormalizedInTask = norm
                liveLastEnqueuedDisplayText = latest
                enqueueLiveCaption(text: latest, shouldArchive: true)
            }
            liveCommittedSegmentCount = segments.count
            return
        }

        // 防极短单词碎片抖动
        if Self.isJitteryShortFragment(latest) && !liveLastEnqueuedDisplayText.isEmpty {
            scheduleLiveNaturalPauseCommit()
            return
        }

        scheduleLiveNaturalPauseCommit()

        // 未定稿结果仅用于主字幕框平滑展示（shouldArchive: false），绝不写入历史记录！
        let elapsed = Date().timeIntervalSince(lastDisplayUpdate)
        if elapsed >= livePartialUpdateInterval {
            if latest != liveLastEnqueuedDisplayText {
                liveLastEnqueuedDisplayText = latest
                enqueueLiveCaption(text: latest, shouldArchive: false)
                lastDisplayUpdate = Date()
            }
        } else if throttleWorkItem == nil {
            let delay = max(0.12, livePartialUpdateInterval - elapsed)
            let gen = sessionGeneration
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.isActive, self.currentIsLive, self.sessionGeneration == gen else { return }
                    self.throttleWorkItem = nil
                    let text = self.livePendingLatestRaw
                    if !text.isEmpty,
                       !Self.isJitteryShortFragment(text) || self.liveLastEnqueuedDisplayText.isEmpty,
                       text != self.liveLastEnqueuedDisplayText {
                        self.liveLastEnqueuedDisplayText = text
                        self.enqueueLiveCaption(text: text, shouldArchive: false)
                        self.lastDisplayUpdate = Date()
                    }
                }
            }
            throttleWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func scheduleLiveNaturalPauseCommit() {
        pauseCommitWorkItem?.cancel()
        let gen = sessionGeneration
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive, self.currentIsLive, self.sessionGeneration == gen else { return }
                if Date().timeIntervalSince(self.lastPartialChangeAt) >= self.naturalPauseCommitInterval - 0.1 {
                    self.commitLiveTrailingSentenceIfNeeded()
                }
            }
        }
        pauseCommitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + naturalPauseCommitInterval, execute: work)
    }

    private func commitLiveTrailingSentenceIfNeeded() {
        let candidate = livePendingLatestRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !Self.isNoiseOrFiller(candidate, isLive: true) else { return }
        let norm = Self.normalizeForComparison(candidate)
        guard !norm.isEmpty, norm != liveLastCommittedNormalizedInTask else { return }
        liveLastCommittedNormalizedInTask = norm
        enqueueLiveCaption(text: candidate, shouldArchive: true)
    }

    /// 仅电台直播使用：与最近 10 条历史严格比对去重（标准化去标点/空格，相同或包含/高重合时跳过或就地更新最后一条）
    private func archiveLiveWithStrictDeduplication(_ rawSentence: String) {
        let sentence = rawSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, !Self.isNoiseOrFiller(sentence, isLive: true) else { return }

        let normNew = Self.normalizeForComparison(sentence)
        guard normNew.count >= 4 else { return }

        let checkCount = min(history.count, 10)
        if checkCount > 0 {
            for offset in 1...checkCount {
                let idx = history.count - offset
                let existing = history[idx]
                let normOld = Self.normalizeForComparison(existing.text)

                // 1. 完全相同，或已有记录包含新句 -> 直接跳过
                if normNew == normOld || normOld.contains(normNew) {
                    return
                }

                // 2. 新句包含旧句：若就是最后一条则原地更新成更完整的句子，否则视为重复片段直接跳过
                if normNew.contains(normOld) {
                    if idx == history.count - 1 {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: nil
                        )
                    }
                    return
                }

                // 3. 词级/二元组重合度 >= 65% -> 高度重合，绝不重复追加
                let overlap = Self.wordOverlapRatio(normOld, normNew)
                if overlap >= 0.65 {
                    if idx == history.count - 1 && sentence.count > existing.text.count {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: nil
                        )
                    }
                    return
                }
            }
        }

        history.append(
            SubtitleHistoryItem(
                timestampLabel: Self.wallClockString(),
                text: sentence,
                sourceLabel: isUsingOnDevice ? "设备端识别" : "实时转写",
                seekTime: nil
            )
        )
        if history.count > 200 {
            history.removeFirst(history.count - 200)
        }
    }

    private func cancelDownloadTask() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
    }

    private func clearTransientSentences() {
        pendingRawText = ""
        currentSentence = ""
        previousSentence = ""
        activeSentenceAnchorTime = playbackTimeProvider?()
    }

    private func updateHealth(_ state: TranscriberHealthState) {
        healthState = state
        statusMessage = state.detailText ?? state.badgeTitle
    }

    // MARK: - 句子级展示、自然停顿切分与相似度去重

    private func handleIncomingTranscript(_ raw: String, isFinal: Bool) {
        if raw != pendingRawText {
            lastPartialChangeAt = Date()
        }
        pendingRawText = raw

        let segmentLimit = currentIsLive ? maxLiveCardLength : maxCardLength
        let segments = Self.splitIntoReadableSegments(
            raw,
            maxLength: segmentLimit,
            splitOnClausePunctuation: currentIsLive
        ).filter { !Self.isNoiseOrFiller($0, isLive: currentIsLive) }
        guard let latest = segments.last else { return }

        // 先把前面已经完整的句子逐一去重归档（保证不漏句，也不重复刷屏）
        if segments.count >= 2 {
            for idx in 0..<(segments.count - 1) {
                archiveWithDeduplication(segments[idx])
            }
        }

        let endedWithPunctuation = latest.last.map { ".?!。？！".contains($0) } ?? false
        if isFinal || endedWithPunctuation {
            throttleWorkItem?.cancel()
            throttleWorkItem = nil
            pauseCommitWorkItem?.cancel()
            pauseCommitWorkItem = nil
            applyCurrentSentence(latest)
            archiveWithDeduplication(latest)
            activeSentenceAnchorTime = playbackTimeProvider?()
            return
        }

        // 电台直播防跳字抖动：若当前只是一个刚开始蹦出的极短单词碎片且尚未结束，先短暂等待合并再刷新主卡片
        if currentIsLive && Self.isJitteryShortFragment(latest) && currentSentence.isEmpty == false {
            scheduleNaturalPauseCommit()
            return
        }

        // 重置自然停顿切分定时器：如果 1.8 秒内没有新词进来，说明说话人停顿了，自动归档这一小段
        scheduleNaturalPauseCommit()

        let activeInterval = currentIsLive ? livePartialUpdateInterval : partialUpdateInterval
        let elapsed = Date().timeIntervalSince(lastDisplayUpdate)
        if elapsed >= activeInterval {
            applyCurrentSentence(latest)
        } else if throttleWorkItem == nil {
            let delay = max(0.08, activeInterval - elapsed)
            let gen = sessionGeneration
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.throttleWorkItem = nil
                    let limit = self.currentIsLive ? self.maxLiveCardLength : self.maxCardLength
                    let currentList = Self.splitIntoReadableSegments(
                        self.pendingRawText,
                        maxLength: limit,
                        splitOnClausePunctuation: self.currentIsLive
                    ).filter { !Self.isNoiseOrFiller($0, isLive: self.currentIsLive) }
                    if let currentLatest = currentList.last,
                       !(self.currentIsLive && Self.isJitteryShortFragment(currentLatest) && !self.currentSentence.isEmpty) {
                        self.applyCurrentSentence(currentLatest)
                    }
                }
            }
            throttleWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func scheduleNaturalPauseCommit() {
        pauseCommitWorkItem?.cancel()
        let gen = sessionGeneration
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive, self.sessionGeneration == gen else { return }
                if Date().timeIntervalSince(self.lastPartialChangeAt) >= self.naturalPauseCommitInterval - 0.1 {
                    self.commitCurrentSentenceIfNeeded()
                }
            }
        }
        pauseCommitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + naturalPauseCommitInterval, execute: work)
    }

    private func commitCurrentSentenceIfNeeded() {
        let trimmed = currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.isNoiseOrFiller(trimmed, isLive: currentIsLive) else { return }
        archiveWithDeduplication(trimmed)
    }

    private func applyCurrentSentence(_ sentence: String) {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if trimmed != currentSentence {
            if currentSentence.isEmpty {
                activeSentenceAnchorTime = playbackTimeProvider?()
            } else if !Self.isHighlySimilarOrRelated(currentSentence, trimmed) {
                // 一旦检测到新句子开始，立刻将旧句移至淡色上一句，并用新句替换高亮区
                previousSentence = currentSentence
                activeSentenceAnchorTime = playbackTimeProvider?()
            }
            currentSentence = trimmed
            lastDisplayUpdate = Date()
            updateHealth(.listening(onDevice: isUsingOnDevice))
        }
    }

    /// 相似度 / 前缀包含去重：
    /// - 若新句与最后一条高度重合，或新句包含旧句（说话人在继续补全同一句），则就地更新最后一条；
    /// - 若旧句已经包含新句（轮换/停顿后的尾部残留片段），直接跳过；
    /// - 同时检查最近 3 条历史，防止同一段开场白反复写入。
    private func archiveWithDeduplication(_ rawSentence: String) {
        let sentence = rawSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, !Self.isNoiseOrFiller(sentence, isLive: currentIsLive) else { return }

        let normNew = Self.normalizeForComparison(sentence)
        guard normNew.count >= 3 else { return }

        // 检查最近 3 条历史，若高度重复则合并或跳过
        let checkCount = min(history.count, 3)
        if checkCount > 0 {
            for offset in 1...checkCount {
                let idx = history.count - offset
                let existing = history[idx]
                let normOld = Self.normalizeForComparison(existing.text)

                // 完全相同，或旧条已经完整包含新句 -> 忽略
                if normNew == normOld || normOld.contains(normNew) {
                    return
                }

                // 新句是旧条的前缀扩展（例如把不完整句补全成完整句）-> 仅当是最新一条时就地替换，否则跳过
                if normNew.contains(normOld) {
                    if idx == history.count - 1 {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: existing.seekTime
                        )
                    }
                    return
                }

                // 词级重合度 >= 72% -> 视为同一句的轻微改写，就地更新最新一条而非新增卡片
                let overlap = Self.wordOverlapRatio(normOld, normNew)
                if overlap >= 0.72 {
                    if idx == history.count - 1 && sentence.count >= existing.text.count {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: existing.seekTime
                        )
                    }
                    return
                }
            }
        }

        let seekSeconds: Double?
        let timeLabel: String
        if currentIsLive {
            seekSeconds = nil
            timeLabel = Self.wallClockString()
        } else {
            let t = max(0, activeSentenceAnchorTime ?? (playbackTimeProvider?() ?? 0))
            seekSeconds = t
            timeLabel = Self.formatPlaybackTime(t)
        }

        history.append(
            SubtitleHistoryItem(
                timestampLabel: timeLabel,
                text: sentence,
                sourceLabel: isUsingOnDevice ? "设备端识别" : "实时转写",
                seekTime: seekSeconds
            )
        )
        if history.count > 200 {
            history.removeFirst(history.count - 200)
        }
    }

    // MARK: - 文本分段与相似度工具

    private static func splitIntoReadableSegments(
        _ text: String,
        maxLength: Int,
        splitOnClausePunctuation: Bool = false
    ) -> [String] {
        var sentences: [String] = []
        var buffer = ""

        for ch in text {
            buffer.append(ch)
            let isSentenceEnd = ".?!。？！".contains(ch)
            let isClauseBreak = splitOnClausePunctuation && ",;—，；".contains(ch) && buffer.count >= 48
            if isSentenceEnd || isClauseBreak {
                let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    sentences.append(trimmed)
                }
                buffer = ""
            }
        }
        let remainder = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remainder.isEmpty {
            sentences.append(remainder)
        }

        // 如果某句过长（无标点长独白），按空格/逗号自然切分成易读短段
        var result: [String] = []
        for sentence in sentences {
            if sentence.count <= maxLength {
                result.append(sentence)
                continue
            }
            let words = sentence.split(separator: " ")
            if words.count <= 1 {
                // 中文无空格长句按字符长度分段
                var start = sentence.startIndex
                while start < sentence.endIndex {
                    let end = sentence.index(start, offsetBy: maxLength, limitedBy: sentence.endIndex) ?? sentence.endIndex
                    result.append(String(sentence[start..<end]))
                    start = end
                }
            } else {
                var chunk = ""
                for word in words {
                    let candidate = chunk.isEmpty ? String(word) : "\(chunk) \(word)"
                    if candidate.count > maxLength && !chunk.isEmpty {
                        result.append(chunk)
                        chunk = String(word)
                    } else {
                        chunk = candidate
                    }
                }
                if !chunk.isEmpty {
                    result.append(chunk)
                }
            }
        }
        return result
    }

    private static func normalizeForComparison(_ text: String) -> String {
        text.lowercased()
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0) }
            .map(String.init)
            .joined()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isHighlySimilarOrRelated(_ a: String, _ b: String) -> Bool {
        let na = normalizeForComparison(a)
        let nb = normalizeForComparison(b)
        if na.isEmpty || nb.isEmpty { return false }
        if na == nb || na.contains(nb) || nb.contains(na) { return true }
        return wordOverlapRatio(na, nb) >= 0.55
    }

    private static func wordOverlapRatio(_ normA: String, _ normB: String) -> Double {
        let wordsA = Set(normA.split(separator: " ").map(String.init))
        let wordsB = Set(normB.split(separator: " ").map(String.init))
        if wordsA.isEmpty || wordsB.isEmpty {
            // CJK 无空格文本按二元组（bigram）相似度计算
            let biA = bigrams(normA)
            let biB = bigrams(normB)
            guard !biA.isEmpty, !biB.isEmpty else { return 0 }
            let inter = biA.intersection(biB).count
            return Double(inter) / Double(min(biA.count, biB.count))
        }
        let intersection = wordsA.intersection(wordsB).count
        return Double(intersection) / Double(min(wordsA.count, wordsB.count))
    }

    private static func bigrams(_ s: String) -> Set<String> {
        let chars = Array(s)
        guard chars.count >= 2 else { return Set([s]) }
        var set = Set<String>()
        for i in 0..<(chars.count - 1) {
            set.insert(String(chars[i...i + 1]))
        }
        return set
    }

    /// 判断是否为直播识别中刚开始跳出的极短单词碎片（等待凑成有意义的短语再刷新）
    private static func isJitteryShortFragment(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.contains(" ") {
            let words = cleaned.split(separator: " ")
            return words.count < 2 && cleaned.count < 8
        }
        // 单个英文短词 (< 8 字符) 视为未稳定碎片；中文 3 字以上可显示
        let isASCIIOnly = cleaned.unicodeScalars.allSatisfy { $0.isASCII }
        return isASCIIOnly ? cleaned.count < 8 : cleaned.count < 3
    }

    private static func isNoiseOrFiller(_ text: String, isLive: Bool = false) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        let letterCount = cleaned.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        if letterCount < (isLive ? 3 : 2) {
            return true
        }
        let fillerSet: Set<String> = [
            "uh", "um", "umm", "hm", "hmm", "ah", "oh", "eh", "mmm",
            "[music]", "(music)", "music", "applause", "[applause]"
        ]
        if fillerSet.contains(lower) {
            return true
        }
        if isLive {
            let liveNoiseSet: Set<String> = [
                "advert", "advertisement", "commercial", "sponsor",
                "thank you", "okay", "yeah", "yes", "no", "well", "so"
            ]
            if liveNoiseSet.contains(lower) {
                return true
            }
        }
        return false
    }

    private static func wallClockString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }

    private static func formatPlaybackTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    private static func stableFilenameHash(_ string: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }

    private static func fileTypeHint(for url: URL) -> AudioFileTypeID {
        let ext = url.pathExtension.lowercased()
        if ext == "mp3" { return kAudioFileMP3Type }
        if ext == "aac" { return kAudioFileAAC_ADTSType }
        return 0
    }
}

// MARK: - 播客精准时间同步音频读取器（严格跟随 AVPlayer.currentTime，不超前暴冲也不从 00:00 重复）

private final class SyncedPodcastAudioFeeder {
    private let fileURL: URL
    private let initialTime: Double
    private let leadSeconds: Double
    private let currentTimeProvider: () async -> Double
    private let isPlayingProvider: () async -> Bool
    private let onPCMBuffer: (AVAudioPCMBuffer) -> Void
    private let onReachedEnd: () -> Void
    private let onError: (String) -> Void

    private var feedTask: Task<Void, Never>?

    init(
        fileURL: URL,
        initialTime: Double,
        leadSeconds: Double,
        currentTimeProvider: @escaping () async -> Double,
        isPlayingProvider: @escaping () async -> Bool,
        onPCMBuffer: @escaping (AVAudioPCMBuffer) -> Void,
        onReachedEnd: @escaping () -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.fileURL = fileURL
        self.initialTime = initialTime
        self.leadSeconds = leadSeconds
        self.currentTimeProvider = currentTimeProvider
        self.isPlayingProvider = isPlayingProvider
        self.onPCMBuffer = onPCMBuffer
        self.onReachedEnd = onReachedEnd
        self.onError = onError
    }

    func start() {
        stop()
        feedTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.runLoop()
        }
    }

    func stop() {
        feedTask?.cancel()
        feedTask = nil
    }

    private func runLoop() async {
        let audioFile: AVAudioFile
        do {
            audioFile = try AVAudioFile(forReading: fileURL)
        } catch {
            onError(error.localizedDescription)
            return
        }

        let sourceFormat = audioFile.processingFormat
        let sampleRate = sourceFormat.sampleRate
        guard sampleRate > 0 else {
            onError("音频采样率无效")
            return
        }

        // 转为 16kHz 单声道 Float32 PCM，最适配 SFSpeechRecognizer
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ),
        let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            onError("无法初始化音频格式转换器")
            return
        }

        let startFrame = AVAudioFramePosition(max(0, initialTime) * sampleRate)
        audioFile.framePosition = min(startFrame, audioFile.length)

        let chunkDuration: Double = 0.25
        let framesPerChunk = AVAudioFrameCount(max(1024, Int(sampleRate * chunkDuration)))

        while !Task.isCancelled {
            let playing = await isPlayingProvider()
            if !playing {
                try? await Task.sleep(nanoseconds: 150_000_000)
                continue
            }

            let playerTime = await currentTimeProvider()
            let targetReadTime = playerTime + leadSeconds
            let currentReadTime = Double(audioFile.framePosition) / sampleRate

            // 如果读取进度已经超前播放位置超过 0.35 秒，安静等待音频追上（完美适应 0.8x / 1.0x 倍速）
            if currentReadTime > targetReadTime + 0.35 {
                try? await Task.sleep(nanoseconds: 120_000_000)
                continue
            }

            // 如果读取进度落后播放位置超过 2.5 秒，直接快进对齐到当前播放点
            if targetReadTime - currentReadTime > 2.5 {
                let alignedFrame = AVAudioFramePosition(max(0, targetReadTime) * sampleRate)
                audioFile.framePosition = min(alignedFrame, audioFile.length)
            }

            if audioFile.framePosition >= audioFile.length {
                onReachedEnd()
                return
            }

            guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: framesPerChunk) else {
                return
            }
            do {
                try audioFile.read(into: inputBuffer, frameCount: framesPerChunk)
            } catch {
                onError(error.localizedDescription)
                return
            }

            if inputBuffer.frameLength == 0 {
                onReachedEnd()
                return
            }

            let ratio = targetFormat.sampleRate / sourceFormat.sampleRate
            let outCapacity = AVAudioFrameCount(max(512, Int(Double(inputBuffer.frameLength) * ratio) + 64))
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                continue
            }

            var provided = false
            var convertError: NSError?
            let status = converter.convert(to: outBuffer, error: &convertError) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return inputBuffer
            }

            if status != .error, outBuffer.frameLength > 0 {
                onPCMBuffer(outBuffer)
            }
        }
    }
}

// MARK: - 播客音频下载代理（带进度回调）

private final class PodcastDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Double) -> Void
    private let onFinished: (URL) -> Void
    private let onError: (String) -> Void

    init(
        onProgress: @escaping (Double) -> Void,
        onFinished: @escaping (URL) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.onProgress = onProgress
        self.onFinished = onFinished
        self.onError = onError
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        onFinished(location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        onError(error.localizedDescription)
    }
}

// MARK: - 直播流代理与解码器（用于 24 小时电台）

private final class AudioStreamSessionDelegate: NSObject, URLSessionDataDelegate {
    private let onResponse: (URLResponse) -> Bool
    private let onData: (Data) -> Void
    private let onError: (String) -> Void

    init(
        onResponse: @escaping (URLResponse) -> Bool,
        onData: @escaping (Data) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.onResponse = onResponse
        self.onData = onData
        self.onError = onError
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        completionHandler(onResponse(response) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        onData(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        onError("音频字幕流连接失败：\(error.localizedDescription)")
    }
}

/// 缓冲队列 + AudioFileStream + AudioConverter，同时兼容 VBR 与 CBR MP3/AAC 直播流
final class StreamAudioDecoder {
    private let queue = DispatchQueue(label: "com.classicalradio.audiodecoder")
    private let onPCMBuffer: (AVAudioPCMBuffer) -> Void
    private let onStatus: (String) -> Void

    /// Plain streams send old audio on connect. HLS audio is already paced, so nothing is dropped.
    private let dropsConnectBurst: Bool
    private var fileTypeHint: AudioFileTypeID
    private var fileStreamID: AudioFileStreamID?
    private var converter: AudioConverterRef?
    private var sourceFormat = AudioStreamBasicDescription()
    private var outputFormat: AVAudioFormat?
    private var isClosed = false
    private var reportedReady = false

    private var queuedPackets: [(data: Data, desc: AudioStreamPacketDescription?)] = []
    private var streamConnectTime: Date?
    private var totalDecodedFrames: Int64 = 0

    private final class PullState {
        let data: Data
        var desc: AudioStreamPacketDescription
        var hasDesc: Bool
        var consumed = false

        init(data: Data, desc: AudioStreamPacketDescription, hasDesc: Bool) {
            self.data = data
            self.desc = desc
            self.hasDesc = hasDesc
        }
    }

    init(
        fileTypeHint: AudioFileTypeID,
        dropsConnectBurst: Bool = true,
        onPCMBuffer: @escaping (AVAudioPCMBuffer) -> Void,
        onStatus: @escaping (String) -> Void
    ) {
        self.fileTypeHint = fileTypeHint
        self.dropsConnectBurst = dropsConnectBurst
        self.onPCMBuffer = onPCMBuffer
        self.onStatus = onStatus
    }

    func updateFileTypeHint(_ hint: AudioFileTypeID) {
        queue.async { [weak self] in
            guard let self, self.fileStreamID == nil else { return }
            self.fileTypeHint = hint
        }
    }

    func appendData(_ data: Data) {
        queue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.openStreamIfNeeded()
            guard let streamID = self.fileStreamID else { return }
            data.withUnsafeBytes { rawBuffer in
                guard let baseAddress = rawBuffer.baseAddress else { return }
                AudioFileStreamParseBytes(streamID, UInt32(rawBuffer.count), baseAddress, [])
            }
            self.drainQueue()
        }
    }

    func close() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isClosed = true
            if let converter = self.converter {
                AudioConverterDispose(converter)
                self.converter = nil
            }
            if let streamID = self.fileStreamID {
                AudioFileStreamClose(streamID)
                self.fileStreamID = nil
            }
            self.queuedPackets.removeAll()
        }
    }

    private func openStreamIfNeeded() {
        guard fileStreamID == nil else { return }
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        var streamID: AudioFileStreamID?
        let status = AudioFileStreamOpen(
            selfPointer,
            { clientData, stream, propertyID, _ in
                let decoder = Unmanaged<StreamAudioDecoder>.fromOpaque(clientData).takeUnretainedValue()
                decoder.handlePropertyChange(stream: stream, propertyID: propertyID)
            },
            { clientData, numberBytes, numberPackets, inputData, packetDescriptions in
                let decoder = Unmanaged<StreamAudioDecoder>.fromOpaque(clientData).takeUnretainedValue()
                decoder.handlePackets(
                    numberBytes: numberBytes,
                    numberPackets: numberPackets,
                    inputData: inputData,
                    packetDescriptions: packetDescriptions
                )
            },
            fileTypeHint,
            &streamID
        )
        if status == noErr {
            fileStreamID = streamID
        }
    }

    private func handlePropertyChange(stream: AudioFileStreamID, propertyID: AudioFileStreamPropertyID) {
        guard propertyID == kAudioFileStreamProperty_DataFormat else { return }
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_DataFormat, &size, &asbd) == noErr else {
            return
        }
        sourceFormat = asbd

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) else { return }
        outputFormat = targetFormat

        if let existing = converter {
            AudioConverterDispose(existing)
            converter = nil
        }

        var inFormat = sourceFormat
        var outFormat = targetFormat.streamDescription.pointee
        var newConverter: AudioConverterRef?
        if AudioConverterNew(&inFormat, &outFormat, &newConverter) == noErr {
            converter = newConverter
            if !reportedReady {
                reportedReady = true
                onStatus("已连接音频流，正在监听语音…")
            }
        }
    }

    private func handlePackets(
        numberBytes: UInt32,
        numberPackets: UInt32,
        inputData: UnsafeRawPointer,
        packetDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?
    ) {
        guard !isClosed, numberBytes > 0 else { return }
        let bytes = Data(bytes: inputData, count: Int(numberBytes))

        if let descs = packetDescriptions {
            for index in 0..<Int(numberPackets) {
                let desc = descs[index]
                let start = Int(desc.mStartOffset)
                let length = Int(desc.mDataByteSize)
                guard start >= 0, length > 0, start + length <= bytes.count else { continue }
                let packetData = bytes.subdata(in: start..<(start + length))
                var localDesc = desc
                localDesc.mStartOffset = 0
                queuedPackets.append((data: packetData, desc: localDesc))
            }
        } else {
            queuedPackets.append((data: bytes, desc: nil))
        }
    }

    private func drainQueue() {
        guard !isClosed, let converter, let outputFormat else { return }

        while !queuedPackets.isEmpty {
            let packet = queuedPackets.removeFirst()
            let frameCapacity: AVAudioFrameCount = 4096
            guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: frameCapacity) else {
                return
            }
            pcmBuffer.frameLength = frameCapacity

            let hasDesc = packet.desc != nil
            let desc = packet.desc ?? AudioStreamPacketDescription(
                mStartOffset: 0,
                mVariableFramesInPacket: 0,
                mDataByteSize: UInt32(packet.data.count)
            )

            let state = PullState(data: packet.data, desc: desc, hasDesc: hasDesc)
            let statePtr = Unmanaged.passUnretained(state).toOpaque()
            var ioOutputPackets = frameCapacity

            let status = packet.data.withUnsafeBytes { rawBytes -> OSStatus in
                guard rawBytes.baseAddress != nil else { return -50 }
                return AudioConverterFillComplexBuffer(
                    converter,
                    { _, ioNumberDataPackets, ioData, outDataPacketDescription, inUserData in
                        guard let inUserData else {
                            ioNumberDataPackets.pointee = 0
                            return noErr
                        }
                        let pull = Unmanaged<PullState>.fromOpaque(inUserData).takeUnretainedValue()
                        if pull.consumed || pull.data.isEmpty {
                            ioNumberDataPackets.pointee = 0
                            return -1
                        }
                        pull.consumed = true

                        return pull.data.withUnsafeBytes { buf in
                            ioData.pointee.mNumberBuffers = 1
                            ioData.pointee.mBuffers.mNumberChannels = 1
                            ioData.pointee.mBuffers.mDataByteSize = UInt32(buf.count)
                            ioData.pointee.mBuffers.mData = UnsafeMutableRawPointer(mutating: buf.baseAddress)
                            if pull.hasDesc, let outDesc = outDataPacketDescription {
                                withUnsafeMutablePointer(to: &pull.desc) { ptr in
                                    outDesc.pointee = ptr
                                }
                            }
                            ioNumberDataPackets.pointee = 1
                            return noErr
                        }
                    },
                    statePtr,
                    &ioOutputPackets,
                    pcmBuffer.mutableAudioBufferList,
                    nil
                )
            }

            if (status == noErr || status == -1), ioOutputPackets > 0 {
                pcmBuffer.frameLength = ioOutputPackets
                // 过滤电台服务器连接瞬间的历史突增预加载（burst-on-connect）：
                // 若连接首秒内解码出的音频时长超过实际经过时间 + 1.2 秒，丢弃超前突发包，避免一开播就抢跑十几秒
                let now = Date()
                if streamConnectTime == nil {
                    streamConnectTime = now
                }
                totalDecodedFrames += Int64(ioOutputPackets)
                let decodedSeconds = Double(totalDecodedFrames) / outputFormat.sampleRate
                let elapsedWall = now.timeIntervalSince(streamConnectTime ?? now)
                if dropsConnectBurst && elapsedWall < 2.0 && decodedSeconds > elapsedWall + 1.2 {
                    continue
                }
                onPCMBuffer(pcmBuffer)
            }
        }
    }
}
