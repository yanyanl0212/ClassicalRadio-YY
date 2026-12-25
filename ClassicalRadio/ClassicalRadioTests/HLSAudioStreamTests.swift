import AVFoundation
import XCTest

final class HLSPlaylistTests: XCTestCase {
    private let baseURL = URL(string: "https://radio.example/live/index.m3u8")!

    func testHLSPlaylist_Parse_MediaPlaylist() throws {
        let playlist = try HLSPlaylist.parse("""
        #EXTM3U
        #EXT-X-MEDIA-SEQUENCE:41
        #EXT-X-TARGETDURATION:8
        #EXTINF:7.01, no desc
        //cdn.example/a.aac
        #EXT-X-PROGRAM-DATE-TIME:2026-12-25T12:47:00.817+0800
        #EXTINF:6.4,
        b.ts?token=1
        """, baseURL: baseURL)

        XCTAssertEqual(playlist, .media([
            .init(sequence: 41, url: URL(string: "https://cdn.example/a.aac")!, duration: 7.01),
            .init(sequence: 42, url: URL(string: "https://radio.example/live/b.ts?token=1")!, duration: 6.4,
                  date: Date(timeIntervalSince1970: 1_798_174_020.817))
        ], targetDuration: 8))
    }

    func testHLSPlaylist_Parse_ReadsWhenSegmentsWereOnAir() throws {
        let text = """
        #EXTM3U
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:7
        #EXT-X-PROGRAM-DATE-TIME:2025-12-08T10:00:00.500Z
        #EXTINF:6.4,
        a.ts
        #EXTINF:6.4,
        b.ts
        #EXT-X-PROGRAM-DATE-TIME:2025-12-08T10:00:20+00:00
        #EXTINF:6.4,
        c.ts
        """

        guard case .media(let segments, _) = try HLSPlaylist.parse(text, baseURL: baseURL) else {
            return XCTFail("want a media playlist")
        }

        XCTAssertEqual(segments.map { $0.date?.timeIntervalSince1970 }, [1_765_188_000.5, 1_765_188_006.9, 1_765_188_020])
    }

    func testHLSPlaylist_Parse_WindowsLineEndings() throws {
        let playlist = try HLSPlaylist.parse("#EXTM3U\r\n#EXTINF:10,\r\na.ts\r\n", baseURL: baseURL)

        XCTAssertEqual(playlist, .media([
            .init(sequence: 0, url: URL(string: "https://radio.example/live/a.ts")!, duration: 10)
        ], targetDuration: 0))
    }

    func testHLSPlaylist_Parse_MasterPicksSmallestVariant() throws {
        let playlist = try HLSPlaylist.parse("""
        #EXTM3U
        #EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1,BANDWIDTH=320000,CODECS="mp4a.40.2"
        high.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=70400,CODECS="mp4a.40.2"
        low.m3u8
        """, baseURL: baseURL)

        XCTAssertEqual(playlist, .master(URL(string: "https://radio.example/live/low.m3u8")!))
    }

    func testHLSPlaylist_Parse_Errors() {
        let cases: [(name: String, text: String, want: HLSError)] = [
            ("When_NotAPlaylist_Then_Invalid", "<html></html>", .invalidPlaylist),
            ("When_Empty_Then_Invalid", "", .invalidPlaylist),
            ("When_Encrypted_Then_Unsupported", "#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"k\"\n", .unsupportedFormat),
            ("When_FragmentedMP4_Then_Unsupported", "#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n", .unsupportedFormat)
        ]
        for testCase in cases {
            XCTAssertThrowsError(try HLSPlaylist.parse(testCase.text, baseURL: baseURL), testCase.name) {
                XCTAssertEqual($0 as? HLSError, testCase.want, testCase.name)
            }
        }
    }
}

final class HLSSegmentParserTests: XCTestCase {
    func testHLSSegmentParser_AACFrames_RawADTS() throws {
        let frames = makeFrames(count: 5)

        XCTAssertEqual(try HLSSegmentParser.aacFrames(in: Data(frames.joined())), frames)
    }

    func testHLSSegmentParser_AACFrames_SkipsID3Tag() throws {
        let frames = makeFrames(count: 3)
        // The tag body looks like a frame header on purpose.
        let tag = Data([0x49, 0x44, 0x33, 4, 0, 0, 0, 0, 0, 4, 0xFF, 0xF1, 0x50, 0x80])

        XCTAssertEqual(try HLSSegmentParser.aacFrames(in: tag + Data(frames.joined())), frames)
    }

    func testHLSSegmentParser_AACFrames_DropsTruncatedLastFrame() throws {
        let frames = makeFrames(count: 3)

        XCTAssertEqual(try HLSSegmentParser.aacFrames(in: Data(frames.joined()).dropLast(4)), Array(frames.prefix(2)))
    }

    func testHLSSegmentParser_AACFrames_TransportStream() throws {
        let frames = makeFrames(count: 40)

        XCTAssertEqual(try HLSSegmentParser.aacFrames(in: makeTransportStream(frames)), frames)
    }

    func testHLSSegmentParser_AACFrames_Errors() {
        var broken = makeTransportStream(makeFrames(count: 40))
        broken[188 * 3] = 0
        let cases: [(name: String, segment: Data, want: HLSError)] = [
            ("When_Empty_Then_Unsupported", Data(), .unsupportedFormat),
            ("When_NotAudio_Then_Unsupported", Data(repeating: 0x20, count: 1000), .unsupportedFormat),
            ("When_NoAACTrack_Then_Unsupported", makeTransportStream(makeFrames(count: 4), streamType: 0x03), .unsupportedFormat),
            ("When_SyncLost_Then_Invalid", broken, .invalidSegment)
        ]
        for testCase in cases {
            XCTAssertThrowsError(try HLSSegmentParser.aacFrames(in: testCase.segment), testCase.name) {
                XCTAssertEqual($0 as? HLSError, testCase.want, testCase.name)
            }
        }
    }

    /// Random bytes must give an error or frames, never a crash.
    func testHLSSegmentParser_AACFrames_SurvivesCorruptData() {
        var generator = SeededGenerator(state: 42)
        let valid = makeTransportStream(makeFrames(count: 40))
        for _ in 0..<2000 {
            var segment = valid
            for _ in 0..<20 {
                let index = Int.random(in: 0..<segment.count, using: &generator)
                if index % 188 != 0 {
                    segment[index] = UInt8.random(in: 0...255, using: &generator)
                }
            }
            _ = try? HLSSegmentParser.aacFrames(in: segment.prefix(Int.random(in: 0...segment.count, using: &generator)))
        }
    }

    /// Real AAC goes in as a transport stream and must decode to the same length of audio.
    func testHLSSegmentParser_AACFrames_DecodesRealAudio() throws {
        let source = try makeAACFile(seconds: 2)
        let frames = try HLSSegmentParser.aacFrames(in: Data(contentsOf: source))
        let extracted = try HLSSegmentParser.aacFrames(in: makeTransportStream(frames))
        let output = source.deletingLastPathComponent().appendingPathComponent("extracted.aac")
        try Data(extracted.joined()).write(to: output)

        let file = try AVAudioFile(forReading: output)
        XCTAssertEqual(Double(file.length) / file.fileFormat.sampleRate, 2, accuracy: 0.2)
    }
}

final class HLSAudioStreamTests: XCTestCase {
    private let playlistURL = URL(string: "https://radio.example/live.m3u8")!

    func testHLSAudioStream_StartPosition() {
        let segments = makeSegments(10...14)
        // Segments last 6 s, so AVPlayer plays 18 s behind the end of the playlist.
        let cases: [(name: String, lead: Double, want: HLSAudioStream.Position)] = [
            ("When_LeadEndsOnSegment_Then_StartsNow", 6, .init(sequence: 13, frame: 0, dueAt: 100)),
            ("When_SegmentIsTooNew_Then_Waits", 10, .init(sequence: 14, frame: 0, dueAt: 102)),
            ("When_SegmentIsTooOld_Then_CatchesUp", 8, .init(sequence: 13, frame: 0, dueAt: 98)),
            ("When_NoLead_Then_StartsWithPlayer", 0, .init(sequence: 12, frame: 0, dueAt: 100))
        ]
        for testCase in cases {
            XCTAssertEqual(
                HLSAudioStream.startPosition(in: segments, targetDuration: 6, leadSeconds: testCase.lead, now: 100),
                testCase.want,
                testCase.name
            )
        }
        XCTAssertNil(HLSAudioStream.startPosition(in: [], targetDuration: 6, leadSeconds: 10, now: 100))
    }

    func testHLSAudioStream_StartPosition_FollowsThePlayer() {
        let onAir = Date(timeIntervalSince1970: 1_000)
        let dated = makeSegments(10...14).enumerated().map { index, segment in
            HLSPlaylist.Segment(
                sequence: segment.sequence, url: segment.url, duration: segment.duration,
                date: onAir.addingTimeInterval(Double(index) * 6)
            )
        }
        // Read 2 s ago, so the player is now at second 5 of the playlist.
        let player = HLSPlayerPoint(at: 98, date: onAir.addingTimeInterval(3))
        let cases: [(name: String, segments: [HLSPlaylist.Segment], lead: Double, want: HLSAudioStream.Position)] = [
            ("When_StationTellsTime_Then_WaitsForTheSegmentThatStartsThere", dated, 10, .init(sequence: 13, frame: 0, dueAt: 103)),
            ("When_LeadEndsOnSegment_Then_StartsNow", dated, 7, .init(sequence: 12, frame: 0, dueAt: 100)),
            ("When_LeadIsPastThePlaylist_Then_AssumesWhereThePlayerIs", dated, 40, .init(sequence: 14, frame: 0, dueAt: 72)),
            ("When_StationTellsNoTime_Then_AssumesWhereThePlayerIs", makeSegments(10...14), 6, .init(sequence: 13, frame: 0, dueAt: 100))
        ]
        for testCase in cases {
            XCTAssertEqual(
                HLSAudioStream.startPosition(
                    in: testCase.segments, targetDuration: 6, leadSeconds: testCase.lead, playerPoint: player, now: 100
                ),
                testCase.want,
                testCase.name
            )
        }
    }

    func testHLSAudioStream_Start_EmitsSegmentsInOrderAtPlaybackSpeed() async {
        let server = FakeServer()
        let received = await runStream(server, untilSequence: 15)

        XCTAssertEqual(received.audio, server.audio(14...15))
        // Waits 2 s to keep the lead, then plays 12 s of audio. The last chunk is not waited for.
        XCTAssertEqual(server.clock.time, 14, accuracy: 0.6)
    }

    func testHLSAudioStream_Start_ResumesWithoutGapOrRepeat() async {
        let server = FakeServer()
        var audio = Data()
        var position: HLSAudioStream.Position?
        for stop in [(14, 20), (15, 60), (17, 30), (20, 60)] {
            let received = await runStream(server, resumeAt: position, untilSequence: stop.0, frame: stop.1)
            audio += received.audio
            position = received.position
            // A reconnect takes time, and must not push the audio later and later.
            server.clock.time += 2
        }

        XCTAssertEqual(audio, server.audio(14...20))
        XCTAssertEqual(server.clock.time, 2 + 7 * 6 + 2, accuracy: 0.6)
    }

    func testHLSAudioStream_Start_StartsOverWhenPositionIsUnusable() async {
        let cases: [(name: String, position: HLSAudioStream.Position)] = [
            ("Given_FarBehind_Then_StartsOver", .init(sequence: 12, frame: 5, dueAt: -30)),
            ("Given_Expired_Then_StartsOver", .init(sequence: 3, frame: 0, dueAt: 0)),
            ("Given_SequenceReset_Then_StartsOver", .init(sequence: 900, frame: 0, dueAt: 0))
        ]
        for testCase in cases {
            let server = FakeServer()
            let received = await runStream(server, resumeAt: testCase.position, untilSequence: 14)
            XCTAssertEqual(received.audio, server.audio(14...14), testCase.name)
        }
    }

    func testHLSAudioStream_Start_WaitsWhenPlaylistIsStale() async {
        let server = FakeServer()
        let received = await runStream(server, resumeAt: .init(sequence: 16, frame: 0, dueAt: 0), untilSequence: 16)

        XCTAssertEqual(received.audio, server.audio(16...16))
    }

    /// The decoder drops audio that arrives too fast on connect. HLS catches up after a reconnect, so it must not.
    func testHLSAudioStream_Start_DecodesEveryFrameAfterReconnect() async throws {
        let frames = try HLSSegmentParser.aacFrames(in: Data(contentsOf: makeAACFile(seconds: 6)))
        let server = FakeServer(frames: frames)
        let received = await runStream(
            server,
            resumeAt: .init(sequence: 12, frame: 0, dueAt: -8),
            untilSequence: 14,
            frame: frames.count
        )

        let decoded = decode(received.audio)
        XCTAssertEqual(decoded, 18, accuracy: 0.5)
    }

    func testHLSAudioStream_Start_FollowsMasterPlaylist() async {
        let server = FakeServer(usesMaster: true)
        let received = await runStream(server, untilSequence: 15)

        XCTAssertEqual(received.audio, server.audio(14...15))
        XCTAssertNil(received.error)
    }

    func testHLSAudioStream_Start_RetriesFailedDownloads() async {
        let server = FakeServer()
        server.failuresLeft = 2
        let received = await runStream(server, untilSequence: 15)

        XCTAssertNil(received.error)
        XCTAssertFalse(received.audio.isEmpty)
    }

    func testHLSAudioStream_Start_ReportsErrorWhenServerStaysDown() async {
        let server = FakeServer()
        server.failuresLeft = .max
        let received = await runStream(server, untilSequence: 15)

        XCTAssertEqual(received.error as? HLSError, .badStatus(503))
        XCTAssertTrue(received.audio.isEmpty)
    }

    func testHLSAudioStream_Stop_EndsQuietly() async throws {
        let server = FakeServer()
        let unexpected = expectation(description: "no callback after stop")
        unexpected.isInverted = true
        var isStopped = false
        let stream = HLSAudioStream(
            url: playlistURL,
            leadSeconds: 10,
            fetch: server.fetch,
            onData: { _, _ in if isStopped { unexpected.fulfill() } },
            onError: { _ in unexpected.fulfill() }
        )
        stream.start()
        try await Task.sleep(for: .milliseconds(200))
        stream.stop()
        try await Task.sleep(for: .milliseconds(50))
        isStopped = true

        await fulfillment(of: [unexpected], timeout: 1)
    }

    private struct Received {
        var audio = Data()
        var position: HLSAudioStream.Position?
        var error: Error?
    }

    /// Runs on the fake clock until the given frame has been emitted, or the stream fails.
    private func runStream(
        _ server: FakeServer,
        resumeAt position: HLSAudioStream.Position? = nil,
        untilSequence sequence: Int,
        frame: Int = FakeServer.framesPerSegment
    ) async -> Received {
        let done = expectation(description: "stream finished")
        var received = Received()
        var isDone = false
        let stream = HLSAudioStream(
            url: playlistURL,
            leadSeconds: 10,
            resumeAt: position,
            fetch: server.fetch,
            now: { server.clock.time },
            sleep: { seconds in
                try Task.checkCancellation()
                if isDone { throw CancellationError() }
                server.clock.time += seconds
            },
            onData: { data, position in
                guard !isDone else { return }
                received.audio += data
                received.position = position
                if position.sequence > sequence || (position.sequence == sequence && position.frame >= frame) {
                    isDone = true
                    done.fulfill()
                }
            },
            onError: { error in
                guard !isDone else { return }
                isDone = true
                received.error = error
                done.fulfill()
            }
        )
        stream.start()
        await fulfillment(of: [done], timeout: 5)
        stream.stop()
        return received
    }

    /// Feeds the audio at once and returns the decoded length in seconds.
    private func decode(_ audio: Data) -> Double {
        let lock = NSLock()
        var sampleCount = 0
        let decoder = StreamAudioDecoder(
            fileTypeHint: kAudioFileAAC_ADTSType,
            dropsConnectBurst: false,
            onPCMBuffer: { buffer in lock.withLock { sampleCount += Int(buffer.frameLength) } },
            onStatus: { _ in }
        )
        decoder.appendData(audio)
        Thread.sleep(forTimeInterval: 1)
        decoder.close()
        return lock.withLock { Double(sampleCount) / 16000 }
    }

    private func makeSegments(_ sequences: ClosedRange<Int>) -> [HLSPlaylist.Segment] {
        sequences.map { .init(sequence: $0, url: URL(string: "https://radio.example/\($0).ts")!, duration: 6) }
    }
}

private final class FakeClock {
    var time: TimeInterval = 0
}

/// A live station: publishes one 6 s segment every 6 s and keeps the last five. Starts at 10...14.
private final class FakeServer {
    static let framesPerSegment = 60

    let clock = FakeClock()
    var failuresLeft = 0
    private let usesMaster: Bool
    private let fixedFrames: [Data]?

    init(usesMaster: Bool = false, frames: [Data]? = nil) {
        self.usesMaster = usesMaster
        self.fixedFrames = frames
    }

    func audio(_ sequences: ClosedRange<Int>) -> Data {
        Data(sequences.flatMap(frames(of:)).joined())
    }

    func fetch(_ url: URL) async throws -> (Data, URL) {
        if failuresLeft > 0 {
            failuresLeft -= 1
            throw HLSError.badStatus(503)
        }
        if url.pathExtension == "ts", let sequence = Int(url.deletingPathExtension().lastPathComponent) {
            return (makeTransportStream(frames(of: sequence)), url)
        }
        if usesMaster, url.lastPathComponent == "live.m3u8" {
            return (Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000\nmedia.m3u8\n".utf8), url)
        }
        let oldest = 10 + Int(clock.time / 6)
        var playlist = "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-MEDIA-SEQUENCE:\(oldest)\n"
        for sequence in oldest..<(oldest + 5) {
            playlist += "#EXTINF:6,\n\(sequence).ts\n"
        }
        return (Data(playlist.utf8), url)
    }

    private func frames(of sequence: Int) -> [Data] {
        fixedFrames ?? makeFrames(count: Self.framesPerSegment, seed: sequence)
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 33)
    }
}

/// ADTS frames with a valid header and a body that differs per seed and frame.
private func makeFrames(count: Int, seed: Int = 0) -> [Data] {
    (0..<count).map { index in
        let body = [UInt8](repeating: UInt8((seed * 31 + index) % 200), count: 90 + index % 7)
        let length = body.count + 7
        return Data([
            0xFF, 0xF1, 0x50, 0x80 | UInt8(length >> 11), UInt8(length >> 3 & 0xFF), UInt8(length & 7) << 5 | 0x1F, 0xFC
        ] + body)
    }
}

/// Wraps frames the way a radio encoder does: tables first, then PES units that split frames across packets.
private func makeTransportStream(_ frames: [Data], streamType: UInt8 = 0x0F) -> Data {
    let programMapPID = 0x100, audioPID = 0x101
    let checksum: [UInt8] = [0, 0, 0, 0]
    let association: [UInt8] = [0, 0x00, 0xB0, 13, 0, 1, 0xC1, 0, 0, 0, 1, 0xE1, 0x00] + checksum
    let programMap: [UInt8] = [0, 0x02, 0xB0, 18, 0, 1, 0xC1, 0, 0, 0xE1, 0x01, 0xF0, 0, streamType, 0xE1, 0x01, 0xF0, 0] + checksum

    var stream = makePackets(association, pid: 0) + makePackets(programMap, pid: programMapPID)
    for start in stride(from: 0, to: frames.count, by: 8) {
        let unit = frames[start..<min(start + 8, frames.count)].joined()
        stream += makePackets([0, 0, 1, 0xC0, 0, 0, 0x80, 0x80, 5, 0x21, 0, 1, 0, 1] + unit, pid: audioPID)
    }
    return stream
}

private func makePackets(_ payload: [UInt8], pid: Int) -> Data {
    var packets = Data()
    for start in stride(from: 0, to: payload.count, by: 184) {
        let chunk = payload[start..<min(start + 184, payload.count)]
        let padding = 184 - chunk.count
        packets += [0x47, (start == 0 ? 0x40 : 0) | UInt8(pid >> 8), UInt8(pid & 0xFF), padding > 0 ? 0x30 : 0x10]
        if padding > 0 {
            packets.append(UInt8(padding - 1))
            if padding > 1 {
                packets += [0] + [UInt8](repeating: 0xFF, count: padding - 2)
            }
        }
        packets += chunk
    }
    return packets
}

private func makeAACFile(seconds: Double) throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("source.aac")
    let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    let count = AVAudioFrameCount(seconds * 44100)
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count)!
    buffer.frameLength = count
    for index in 0..<Int(count) {
        buffer.floatChannelData![0][index] = sin(Float(index) * 440 * 2 * .pi / 44100) * 0.5
    }
    try file.write(from: buffer)
    return url
}
