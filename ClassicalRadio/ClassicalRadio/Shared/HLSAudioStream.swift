import Foundation

enum HLSError: LocalizedError, Equatable {
    case invalidPlaylist
    case invalidSegment
    case unsupportedFormat
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidPlaylist: return "电台播放清单无法解析"
        case .invalidSegment: return "电台音频片段已损坏"
        case .unsupportedFormat: return "该电台的音频格式暂不支持字幕识别"
        case .badStatus(let code): return "电台服务器返回 \(code)"
        }
    }
}

/// An HLS playlist: either a list of audio segments, or a pointer to the playlist that has them.
enum HLSPlaylist: Equatable {
    struct Segment: Equatable {
        let sequence: Int
        let url: URL
        let duration: Double
        /// When the station says this segment was on air. Many stations do not say.
        var date: Date?
    }

    case master(URL)
    case media([Segment], targetDuration: Double)

    static func parse(_ text: String, baseURL: URL) throws -> HLSPlaylist {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.first?.hasPrefix("#EXTM3U") == true else { throw HLSError.invalidPlaylist }

        var variants: [(bandwidth: Int, url: URL)] = []
        var segments: [Segment] = []
        var sequence = 0
        var targetDuration = 0.0
        var pendingBandwidth: Int?
        var pendingDuration: Double?
        var nextDate: Date?

        for line in lines where !line.isEmpty {
            if let value = line.value(after: "#EXT-X-MEDIA-SEQUENCE:") {
                sequence = Int(value) ?? 0
            } else if let value = line.value(after: "#EXT-X-TARGETDURATION:") {
                targetDuration = Double(value) ?? 0
            } else if let value = line.value(after: "#EXT-X-STREAM-INF:") {
                pendingBandwidth = bandwidth(in: value)
            } else if let value = line.value(after: "#EXTINF:") {
                pendingDuration = Double(value.prefix { $0 != "," })
            } else if let value = line.value(after: "#EXT-X-PROGRAM-DATE-TIME:") {
                nextDate = date(from: value)
            } else if let value = line.value(after: "#EXT-X-KEY:"), !value.contains("METHOD=NONE") {
                throw HLSError.unsupportedFormat
            } else if line.hasPrefix("#EXT-X-MAP:") {
                // Fragmented MP4 needs a different demuxer.
                throw HLSError.unsupportedFormat
            } else if !line.hasPrefix("#") {
                guard let url = URL(string: line, relativeTo: baseURL)?.absoluteURL else {
                    throw HLSError.invalidPlaylist
                }
                if let bandwidth = pendingBandwidth {
                    variants.append((bandwidth, url))
                } else if let duration = pendingDuration, duration > 0 {
                    segments.append(Segment(sequence: sequence, url: url, duration: duration, date: nextDate))
                    sequence += 1
                    nextDate = nextDate?.addingTimeInterval(duration)
                }
                pendingBandwidth = nil
                pendingDuration = nil
            }
        }

        // Speech needs little quality, so take the smallest variant.
        if let variant = variants.min(by: { $0.bandwidth < $1.bandwidth }) {
            return .master(variant.url)
        }
        return .media(segments, targetDuration: targetDuration)
    }

    private static func date(from text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) {
                return date
            }
        }
        return nil
    }

    private static func bandwidth(in attributes: String) -> Int {
        for attribute in attributes.split(separator: ",") {
            if let value = String(attribute).trimmingCharacters(in: .whitespaces).value(after: "BANDWIDTH=") {
                return Int(value) ?? .max
            }
        }
        return .max
    }
}

/// Extracts the AAC frames from one HLS segment.
enum HLSSegmentParser {
    private static let packetSize = 188
    private static let syncByte: UInt8 = 0x47
    private static let aacStreamType: UInt8 = 0x0F

    static func aacFrames(in segment: Data) throws -> [Data] {
        let bytes = [UInt8](segment)
        let isTransportStream = bytes.count >= packetSize
            && bytes[0] == syncByte
            && (bytes.count == packetSize || bytes[packetSize] == syncByte)
        let frames = splitADTS(isTransportStream ? try demuxTransportStream(bytes) : bytes)
        guard !frames.isEmpty else { throw HLSError.unsupportedFormat }
        return frames
    }

    private static func demuxTransportStream(_ bytes: [UInt8]) throws -> [UInt8] {
        var programMapPID: Int?
        var audioPID: Int?
        var audio: [UInt8] = []

        for start in stride(from: 0, through: bytes.count - packetSize, by: packetSize) {
            let packet = bytes[start..<(start + packetSize)]
            guard packet[start] == syncByte else { throw HLSError.invalidSegment }

            let startsUnit = packet[start + 1] & 0x40 != 0
            let pid = Int(packet[start + 1] & 0x1F) << 8 | Int(packet[start + 2])
            let hasAdaptation = packet[start + 3] & 0x20 != 0
            let hasPayload = packet[start + 3] & 0x10 != 0
            let offset = start + 4 + (hasAdaptation ? 1 + Int(packet[start + 4]) : 0)
            guard hasPayload, offset < packet.endIndex else { continue }
            let payload = Array(packet[offset...])

            if pid == 0, startsUnit {
                programMapPID = programMapPID ?? findProgramMapPID(in: payload)
            } else if pid == programMapPID, startsUnit {
                audioPID = audioPID ?? findAudioPID(in: payload)
            } else if pid == audioPID {
                audio += startsUnit ? dropPESHeader(payload) : payload
            }
        }

        guard audioPID != nil else { throw HLSError.unsupportedFormat }
        return audio
    }

    /// Reads the program association table. It fits in one packet for a single-program radio stream.
    private static func findProgramMapPID(in payload: [UInt8]) -> Int? {
        guard let (section, end) = tableSection(in: payload) else { return nil }
        for entry in stride(from: 8, to: end - 3, by: 4) {
            let program = Int(section[entry]) << 8 | Int(section[entry + 1])
            if program != 0 {
                return Int(section[entry + 2] & 0x1F) << 8 | Int(section[entry + 3])
            }
        }
        return nil
    }

    private static func findAudioPID(in payload: [UInt8]) -> Int? {
        guard let (section, end) = tableSection(in: payload), end > 12 else { return nil }
        var entry = 12 + (Int(section[10] & 0x0F) << 8 | Int(section[11]))
        while entry + 5 <= end {
            if section[entry] == aacStreamType {
                return Int(section[entry + 1] & 0x1F) << 8 | Int(section[entry + 2])
            }
            entry += 5 + (Int(section[entry + 3] & 0x0F) << 8 | Int(section[entry + 4]))
        }
        return nil
    }

    /// Returns the table and the index where its entries end, just before the checksum.
    private static func tableSection(in payload: [UInt8]) -> (section: [UInt8], end: Int)? {
        guard let pointer = payload.first else { return nil }
        let section = Array(payload.dropFirst(1 + Int(pointer)))
        guard section.count >= 12 else { return nil }
        let length = 3 + (Int(section[1] & 0x0F) << 8 | Int(section[2]))
        return (section, min(length, section.count) - 4)
    }

    private static func dropPESHeader(_ payload: [UInt8]) -> [UInt8] {
        guard payload.count >= 9, payload[0] == 0, payload[1] == 0, payload[2] == 1 else { return payload }
        return Array(payload.dropFirst(9 + Int(payload[8])))
    }

    /// Skips anything between frames, such as an ID3 tag at the start of a segment.
    private static func splitADTS(_ bytes: [UInt8]) -> [Data] {
        var frames: [Data] = []
        var index = id3TagLength(bytes)
        while let length = adtsFrameLength(bytes, at: &index) {
            frames.append(Data(bytes[index..<(index + length)]))
            index += length
        }
        return frames
    }

    /// Moves `index` to the next complete frame and returns its length.
    private static func adtsFrameLength(_ bytes: [UInt8], at index: inout Int) -> Int? {
        while index + 7 <= bytes.count {
            if isADTSHeader(bytes, at: index) {
                let length = Int(bytes[index + 3] & 0x03) << 11 | Int(bytes[index + 4]) << 3 | Int(bytes[index + 5]) >> 5
                let next = index + length
                // Audio data can look like a header, so the next frame must start right after this one.
                if length > 7, next == bytes.count || (next + 1 < bytes.count && isADTSHeader(bytes, at: next)) {
                    return length
                }
            }
            index += 1
        }
        return nil
    }

    private static func isADTSHeader(_ bytes: [UInt8], at index: Int) -> Bool {
        bytes[index] == 0xFF && bytes[index + 1] & 0xF6 == 0xF0
    }

    private static func id3TagLength(_ bytes: [UInt8]) -> Int {
        guard bytes.count >= 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return 0 }
        return 10 + bytes[6...9].reduce(0) { $0 << 7 | Int($1 & 0x7F) }
    }
}

/// Where AVPlayer was in a live HLS stream at one moment.
struct HLSPlayerPoint: Equatable {
    /// System uptime when this was read.
    let at: TimeInterval
    /// The station's own time for what the player was playing.
    let date: Date
}

/// Downloads a live HLS radio stream and emits AAC at playback speed, like a plain AAC stream does.
final class HLSAudioStream {
    /// The next audio to emit and when. Pass it to a new stream to continue without a gap.
    struct Position: Equatable {
        let sequence: Int
        let frame: Int
        let dueAt: TimeInterval
    }

    /// Returns the body and the final URL, which relative segment paths are resolved against.
    typealias Fetch = (URL) async throws -> (Data, URL)

    private static let chunkSeconds = 0.5
    private static let pollSeconds = 1.0
    private static let maxFetchAttempts = 3
    private static let maxLagSeconds = 10.0
    /// An older playlist from another CDN server can end this many segments early.
    private static let maxStaleSegments = 3
    /// Where AVPlayer plays when nothing better is known: this many target durations behind the end of the playlist.
    private static let playerHoldBackSegments = 3.0

    private let url: URL
    private let leadSeconds: Double
    private let playerPoint: HLSPlayerPoint?
    private let resumePosition: Position?
    private let fetch: Fetch
    private let now: () -> TimeInterval
    private let sleep: (TimeInterval) async throws -> Void
    private let onData: (Data, Position) -> Void
    private let onError: (Error) -> Void
    private var task: Task<Void, Never>?

    /// `leadSeconds` is how far ahead of AVPlayer the audio runs.
    init(
        url: URL,
        leadSeconds: Double,
        playerPoint: HLSPlayerPoint? = nil,
        resumeAt resumePosition: Position? = nil,
        fetch: @escaping Fetch = HLSAudioStream.fetchOverHTTP,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        sleep: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
        onData: @escaping (Data, Position) -> Void,
        onError: @escaping (Error) -> Void
    ) {
        self.url = url
        self.leadSeconds = leadSeconds
        self.playerPoint = playerPoint
        self.resumePosition = resumePosition
        self.fetch = fetch
        self.now = now
        self.sleep = sleep
        self.onData = onData
        self.onError = onError
    }

    func start() {
        stop()
        task = Task.detached(priority: .userInitiated) { [self] in
            do {
                try await run()
            } catch {
                if !Task.isCancelled {
                    onError(error)
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// Starts `leadSeconds` ahead of AVPlayer. With the station's own times this is exact:
    /// it waits for the next segment that starts there. Without them it assumes where the player is
    /// and picks the closest segment, and `dueAt` corrects the difference. That can be seconds off.
    static func startPosition(
        in segments: [HLSPlaylist.Segment],
        targetDuration: Double,
        leadSeconds: Double,
        playerPoint: HLSPlayerPoint? = nil,
        now: TimeInterval
    ) -> Position? {
        if let point = playerPoint {
            let wanted = point.date.addingTimeInterval(now - point.at + leadSeconds)
            for segment in segments {
                if let date = segment.date, date >= wanted {
                    return Position(sequence: segment.sequence, frame: 0, dueAt: now + date.timeIntervalSince(wanted))
                }
            }
        }
        let wantedDistance = playerHoldBackSegments * targetDuration - leadSeconds
        var distance = 0.0
        var best: (sequence: Int, offset: Double)?
        for segment in segments.reversed() {
            distance += segment.duration
            let offset = wantedDistance - distance
            if best.map({ abs(offset) < abs($0.offset) }) ?? true {
                best = (segment.sequence, offset)
            }
        }
        return best.map { Position(sequence: $0.sequence, frame: 0, dueAt: now + $0.offset) }
    }

    private func run() async throws {
        var playlistURL = url
        var position = resumePosition

        while true {
            try Task.checkCancellation()
            let (segments, targetDuration) = try await loadSegments(from: &playlistURL)
            if let current = position, let newest = segments.last,
               (newest.sequence + 1...newest.sequence + Self.maxStaleSegments).contains(current.sequence) {
                try await sleep(Self.pollSeconds)
                continue
            }

            // Too far behind, expired, or renumbered by the station: start over.
            if let current = position,
               now() - current.dueAt > Self.maxLagSeconds || !segments.contains(where: { $0.sequence == current.sequence }) {
                position = nil
            }
            guard let current = position ?? Self.startPosition(
                in: segments, targetDuration: targetDuration, leadSeconds: leadSeconds, playerPoint: playerPoint, now: now()
            ), let segment = segments.first(where: { $0.sequence == current.sequence }) else {
                try await sleep(Self.pollSeconds)
                continue
            }

            let (data, _) = try await fetchWithRetry(segment.url)
            let frames = try HLSSegmentParser.aacFrames(in: data)
            position = try await emit(frames, of: segment, from: current)
        }
    }

    private func loadSegments(from playlistURL: inout URL) async throws -> ([HLSPlaylist.Segment], Double) {
        // A master playlist points to a media playlist, never to another master.
        for _ in 0..<2 {
            let (data, finalURL) = try await fetchWithRetry(playlistURL)
            switch try HLSPlaylist.parse(String(decoding: data, as: UTF8.self), baseURL: finalURL) {
            case .media(let segments, let targetDuration): return (segments, targetDuration)
            case .master(let variantURL): playlistURL = variantURL
            }
        }
        throw HLSError.invalidPlaylist
    }

    /// Emits the rest of a segment and returns the start of the next one.
    private func emit(
        _ frames: [Data],
        of segment: HLSPlaylist.Segment,
        from start: Position
    ) async throws -> Position {
        let frameSeconds = segment.duration / Double(frames.count)
        let framesPerChunk = max(1, Int(Self.chunkSeconds / frameSeconds))
        var position = Position(sequence: segment.sequence, frame: min(start.frame, frames.count), dueAt: start.dueAt)

        while position.frame < frames.count {
            let wait = position.dueAt - now()
            if wait > 0 {
                try await sleep(wait)
            }
            try Task.checkCancellation()
            let end = min(position.frame + framesPerChunk, frames.count)
            let chunk = Data(frames[position.frame..<end].joined())
            position = Position(
                sequence: segment.sequence,
                frame: end,
                dueAt: position.dueAt + Double(end - position.frame) * frameSeconds
            )
            if end == frames.count {
                position = Position(sequence: segment.sequence + 1, frame: 0, dueAt: position.dueAt)
            }
            onData(chunk, position)
            if position.frame == 0 {
                return position
            }
        }
        return Position(sequence: segment.sequence + 1, frame: 0, dueAt: position.dueAt)
    }

    private func fetchWithRetry(_ url: URL) async throws -> (Data, URL) {
        for _ in 1..<Self.maxFetchAttempts {
            do {
                return try await fetch(url)
            } catch {
                try await sleep(Self.pollSeconds)
            }
        }
        return try await fetch(url)
    }

    private static func fetchOverHTTP(_ url: URL) async throws -> (Data, URL) {
        // A cached playlist would hide new segments.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("ClassicalRadio/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            throw HLSError.badStatus(status)
        }
        return (data, response.url ?? url)
    }
}

private extension String {
    func value(after prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
