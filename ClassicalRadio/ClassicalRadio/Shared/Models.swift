import Foundation

enum SourceType: String, Codable, CaseIterable, Identifiable {
    case radio
    case podcast

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .radio:
            return "直播电台"
        case .podcast:
            return "播客"
        }
    }

    var tabTitle: String {
        switch self {
        case .radio:
            return "电台"
        case .podcast:
            return "播客"
        }
    }

    var systemImage: String {
        switch self {
        case .radio:
            return "dot.radiowaves.left.and.right"
        case .podcast:
            return "mic.fill"
        }
    }
}

struct Subscription: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var urlString: String
    var type: SourceType
    var dateAdded: Date
    /// The subtitle language the user picked. Kept as a string so an unknown value cannot break loading the list.
    var speechLanguage: String?
    /// Nil when not starred.
    var starredAt: Date?
    /// The introduction the user wrote. Nil means the one the app ships with, if any.
    var summary: String?

    init(
        id: UUID = UUID(),
        name: String,
        urlString: String,
        type: SourceType,
        dateAdded: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.type = type
        self.dateAdded = dateAdded
    }

    var url: URL? {
        RSSFeedService.makeValidURL(from: urlString)
    }

    var hostDisplay: String {
        url?.host ?? urlString
    }

    var displayedSummary: String? {
        summary ?? StationCatalog.info(for: urlString)?.summary
    }

    /// What the field of the introduction holds after a change. An introduction is one line: where Return adds
    /// a line instead of submitting, it still submits, and the lines of pasted text are joined by spaces.
    static func summaryEdit(_ text: String, from draft: String) -> (draft: String, isSubmitted: Bool) {
        let lines = text.components(separatedBy: .newlines)
        guard lines.count > 1 else { return (text, false) }
        if lines.joined() == draft {
            return (draft, true)
        }
        let joined = lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return (joined, false)
    }
}

struct Episode: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let title: String
    let audioURL: URL
    let pubDate: Date?
    let durationText: String?
    let summary: String?
    let artworkURL: URL?
    let transcriptURL: URL?
    let transcriptType: String?

    init(
        id: String,
        title: String,
        audioURL: URL,
        pubDate: Date?,
        durationText: String?,
        summary: String?,
        artworkURL: URL?,
        transcriptURL: URL? = nil,
        transcriptType: String? = nil
    ) {
        self.id = id
        self.title = title
        self.audioURL = audioURL
        self.pubDate = pubDate
        self.durationText = durationText
        self.summary = summary
        self.artworkURL = artworkURL
        self.transcriptURL = transcriptURL
        self.transcriptType = transcriptType
    }

    var formattedDate: String? {
        guard let pubDate else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: pubDate)
    }

    var metadataLine: String {
        [formattedDate, durationText].compactMap { $0 }.joined(separator: " · ")
    }
}

enum PlaybackItem: Equatable {
    case live(subscriptionID: UUID, name: String, url: URL)
    case episode(subscriptionID: UUID, podcastName: String, episode: Episode)
    case recording(Recording, file: URL)

    /// What the listener calls this kind of thing.
    var kindName: String {
        switch self {
        case .live: "电台"
        case .episode: "播客"
        case .recording: "录音"
        }
    }

    var title: String {
        switch self {
        case .live(_, let name, _):
            return name
        case .episode(_, _, let episode):
            return episode.title
        case .recording(let recording, _):
            return recording.title
        }
    }

    var subtitle: String {
        switch self {
        case .live:
            return "24 小时古典音乐直播"
        case .episode(_, let podcastName, _):
            return podcastName
        case .recording(let recording, _):
            return recording.stationName
        }
    }

    var url: URL {
        switch self {
        case .live(_, _, let url):
            return url
        case .episode(_, _, let episode):
            return episode.audioURL
        case .recording(_, let file):
            return file
        }
    }

    var isLive: Bool {
        if case .live = self { return true }
        return false
    }

    func isPlaying(_ recording: Recording) -> Bool {
        if case .recording(let current, _) = self { return current.id == recording.id }
        return false
    }

    var subscriptionID: UUID {
        switch self {
        case .live(let id, _, _):
            return id
        case .episode(let id, _, _):
            return id
        case .recording(let recording, _):
            return recording.stationID
        }
    }

    var episodeID: String? {
        if case .episode(_, _, let episode) = self {
            return episode.id
        }
        return nil
    }

    func isEpisode(_ episodeID: String, of subscriptionID: UUID) -> Bool {
        self.subscriptionID == subscriptionID && self.episodeID == episodeID
    }

    var transcriptURL: URL? {
        if case .episode(_, _, let episode) = self {
            return episode.transcriptURL
        }
        return nil
    }
}

enum SleepTimerOption: Int, CaseIterable, Identifiable {
    case off = 0
    case fifteen = 15
    case thirty = 30
    case sixty = 60

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off:
            return "关闭定时"
        case .fifteen:
            return "15 分钟"
        case .thirty:
            return "30 分钟"
        case .sixty:
            return "60 分钟"
        }
    }
}

struct TrackHistoryEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let stationID: UUID
    let stationName: String
    let timestamp: Date
    /// The album of the track, when Apple Music had this very recording.
    var artworkURL: URL?

    init(
        id: UUID = UUID(),
        title: String,
        stationID: UUID,
        stationName: String,
        timestamp: Date = Date(),
        artworkURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.stationID = stationID
        self.stationName = stationName
        self.timestamp = timestamp
        self.artworkURL = artworkURL
    }

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: timestamp)
    }
}

/// Why something does not play, in the listener's words. What the system said goes to the log and to `errorDetail`.
enum PlaybackFailure: Equatable {
    case noNetwork
    case unreachable
    case regionBlocked
    case gone

    static let offlineCodes = [
        NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed
    ]

    /// What the server's answer to a second request adds. Nil when it adds nothing.
    init?(httpStatus: Int, isRegionBlock: Bool) {
        switch httpStatus {
        case 451: self = .regionBlocked
        case 403 where isRegionBlock: self = .regionBlocked
        case 404, 410: self = .gone
        default: return nil
        }
    }

    func text(for item: PlaybackItem?) -> String {
        let isEpisode = item.map { !$0.isLive } ?? false
        switch self {
        case .noNetwork:
            return "网络不通，播不了"
        case .unreachable:
            if case .recording = item { return "这段录音播不了" }
            return isEpisode ? "这一集现在播不了，过一会儿再试" : "这个台现在连不上，过一会儿再试"
        case .regionBlocked:
            return isEpisode ? "这一集在你所在的地区听不了" : "这个台在你所在的地区听不了"
        case .gone:
            return isEpisode ? "这一集的音频已经不在了" : "这个台的地址失效了"
        }
    }
}

/// A track title as stations send it, usually "artist - title", split for display.
struct TrackTitleParts: Equatable {
    let title: String
    let artist: String?

    init(_ rawTitle: String) {
        // Some stations leave fields empty, such as " - Title -  - ".
        let parts = rawTitle
            .components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "- ")) }
            .filter { !$0.isEmpty }
        if parts.count > 1 {
            artist = parts[0]
            title = parts.dropFirst().joined(separator: " - ")
        } else {
            artist = nil
            title = parts.first ?? rawTitle
        }
    }

    /// Between tracks, some stations send their own name and website in place of a track.
    static func isStationNotice(_ rawTitle: String, stationName: String) -> Bool {
        TrackTitleParts(rawTitle).artist == stationName
    }

    /// Some stations send the labels of their playout system for jingles, trailers and
    /// voice links: a two-letter code and a year where the artist goes ("TR 2026"),
    /// or "VT" with the date of the recording. A news bulletin has NEWS or HEADLINES there,
    /// and a programme schedule begins with its clock time ("18:00:Nachrichten"),
    /// also when nothing else comes with it ("18:00 Nachrichten").
    static func isPlayoutLabel(_ rawTitle: String) -> Bool {
        if rawTitle.wholeMatch(of: voiceTrackLabel) != nil { return true }
        let parts = TrackTitleParts(rawTitle)
        guard let artist = parts.artist else {
            return parts.title.prefixMatch(of: scheduleEntry) != nil
        }
        if artist.firstMatch(of: bulletinLabel) != nil { return true }
        if artist.prefixMatch(of: clockTimeLabel) != nil { return true }
        return artist.wholeMatch(of: codeAndYearLabel) != nil
    }

    // Regex is not Sendable, and these are only read.
    private nonisolated(unsafe) static let voiceTrackLabel = /VT\s.*\d{4}-\d{2}-\d{2}.*/
    private nonisolated(unsafe) static let bulletinLabel = /\b(NEWS|HEADLINES)\b/.ignoresCase()
    private nonisolated(unsafe) static let clockTimeLabel = /\d{1,2}:\d{2}/
    // A time alone can be the name of a piece ("4:33").
    private nonisolated(unsafe) static let scheduleEntry = /\d{1,2}:\d{2}[\s:]+\S/
    private nonisolated(unsafe) static let codeAndYearLabel = /[A-Z]{2} (19|20)\d{2}/
}

/// The app's own volume, as it is remembered between launches.
enum SavedVolume {
    static let storageKey = "classical_radio_volume_v1"

    /// Full volume until the user has chosen one.
    static func read(from defaults: UserDefaults) -> Float {
        (defaults.object(forKey: storageKey) as? NSNumber)?.floatValue ?? 1
    }
}

struct TranscriptCue: Identifiable, Equatable {
    let id = UUID()
    let startTime: Double
    let endTime: Double
    let text: String

    var formattedStartTime: String {
        let total = max(0, Int(startTime.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

extension Array where Element == TranscriptCue {
    /// The cue being spoken at a time, or else the last one that began before it.
    func activeIndex(at seconds: Double) -> Int? {
        lastIndex { seconds >= $0.startTime && seconds <= $0.endTime + 0.5 }
            ?? lastIndex { $0.startTime <= seconds }
    }
}

struct SubtitleHistoryItem: Identifiable, Equatable {
    let id: UUID
    let timestampLabel: String
    let text: String
    let sourceLabel: String
    let seekTime: Double?

    init(
        id: UUID = UUID(),
        timestampLabel: String,
        text: String,
        sourceLabel: String,
        seekTime: Double?
    ) {
        self.id = id
        self.timestampLabel = timestampLabel
        self.text = text
        self.sourceLabel = sourceLabel
        self.seekTime = seekTime
    }

    /// Keeps the id of the cue, so a list does not lose its place when the cues are read again.
    init(cue: TranscriptCue, sourceLabel: String) {
        self.init(
            id: cue.id,
            timestampLabel: cue.formattedStartTime,
            text: cue.text,
            sourceLabel: sourceLabel,
            seekTime: cue.startTime
        )
    }
}

/// 播客待播队列条目（支持「下一集播放」、删除、调序与本地持久化）
struct QueuedPodcastEpisode: Identifiable, Codable, Equatable {
    var id: UUID
    var subscriptionID: UUID
    var podcastName: String
    var episode: Episode
    var addedAt: Date

    init(
        id: UUID = UUID(),
        subscriptionID: UUID,
        podcastName: String,
        episode: Episode,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.subscriptionID = subscriptionID
        self.podcastName = podcastName
        self.episode = episode
        self.addedAt = addedAt
    }

    var uniqueEpisodeKey: String {
        "\(subscriptionID.uuidString)|\(episode.id)"
    }
}

/// 播客播放历史记录条目（本地持久化，按最近播放时间倒序展示）
struct PodcastPlayHistoryEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var subscriptionID: UUID
    var podcastName: String
    var episode: Episode
    var playedAt: Date
    var completed: Bool
    var lastPositionSeconds: Double?

    init(
        id: UUID = UUID(),
        subscriptionID: UUID,
        podcastName: String,
        episode: Episode,
        playedAt: Date = Date(),
        completed: Bool = false,
        lastPositionSeconds: Double? = nil
    ) {
        self.id = id
        self.subscriptionID = subscriptionID
        self.podcastName = podcastName
        self.episode = episode
        self.playedAt = playedAt
        self.completed = completed
        self.lastPositionSeconds = lastPositionSeconds
    }

    var uniqueEpisodeKey: String {
        "\(subscriptionID.uuidString)|\(episode.id)"
    }

    /// Where to continue from. Nil for a finished episode or one that has barely started.
    var resumePosition: Double? {
        guard !completed, let lastPositionSeconds, lastPositionSeconds > 1 else { return nil }
        return lastPositionSeconds
    }

    var formattedPlayedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: playedAt)
    }
}

/// Podcast playback speeds.
enum PlaybackSpeed {
    /// A tap steps through these.
    static let quick: [Float] = [0.8, 1.0, 1.25, 1.5]
    /// A long press offers these.
    static let all: [Float] = [0.5, 0.8, 1.0, 1.25, 1.5, 1.75, 2.0]

    /// The speed one tap leads to. From a speed outside `quick`, a tap goes back to normal.
    static func next(after rate: Float) -> Float {
        guard let index = quick.firstIndex(where: { abs($0 - rate) < 0.01 }) else { return 1.0 }
        return quick[(index + 1) % quick.count]
    }

    static func text(_ rate: Float) -> String {
        if abs(rate - 1.0) < 0.01 { return "1x" }
        return String(format: "%gx", rate)
    }
}

/// Something heard before, to go back to with one tap.
enum ResumeTarget: Equatable {
    case radio(Subscription)
    case podcast(PodcastPlayHistoryEntry)

    /// The one heard last. A station without a known time counts as older than any episode.
    var sourceType: SourceType {
        switch self {
        case .radio: return .radio
        case .podcast: return .podcast
        }
    }

    /// The same for a station or an episode however often it is heard again.
    var key: String {
        switch self {
        case .radio(let station): return "radio|\(station.id.uuidString)"
        case .podcast(let entry): return "podcast|\(entry.uniqueEpisodeKey)"
        }
    }

    static func latest(radio: Subscription?, radioPlayedAt: Date?, podcast: PodcastPlayHistoryEntry?) -> ResumeTarget? {
        guard let radio else { return podcast.map(ResumeTarget.podcast) }
        guard let podcast else { return .radio(radio) }
        return (radioPlayedAt ?? .distantPast) > podcast.playedAt ? .radio(radio) : .podcast(podcast)
    }
}
