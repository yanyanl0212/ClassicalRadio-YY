import AVFoundation
import XCTest

final class LookAheadRecognitionTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func segment(_ text: String, _ start: Double, _ duration: Double = 0.3) -> SpeechUtteranceCollector.Segment {
        .init(text: text, start: start, duration: duration)
    }

    // MARK: - Utterances

    func testSpeechUtteranceCollector_Add_KeepsEveryUtterance() {
        var collector = SpeechUtteranceCollector()

        collector.add([segment("Welcome", 1.0), segment("back.", 1.3)])
        collector.add([segment("We", 4.0), segment("begin.", 4.3)])

        XCTAssertEqual(collector.words.map(\.text), ["Welcome", "back.", "We", "begin."])
        XCTAssertEqual(collector.words.map(\.start), [1.0, 1.3, 4.0, 4.3])
    }

    func testSpeechUtteranceCollector_Add_When_LastResultRepeatsUtterance_Then_KeptOnce() {
        var collector = SpeechUtteranceCollector()
        let utterance = [segment("We", 4.0), segment("begin.", 4.3)]

        collector.add(utterance)
        collector.add(utterance)
        collector.add([])

        XCTAssertEqual(collector.words.map(\.text), ["We", "begin."])
    }

    func testSpeechUtteranceCollector_Add_When_WordHasTimeZero_Then_ItEndsWhereTheNextBegins() {
        var collector = SpeechUtteranceCollector()

        collector.add([segment("Good", 0, 0.5), segment("evening", 0, 0.25), segment("all.", 21.0, 0.25)])
        collector.add([segment("So", 0, 0.25), segment("then", 25.0, 0.25)])

        XCTAssertEqual(collector.words.map(\.text), ["Good", "evening", "all.", "So", "then"])
        XCTAssertEqual(collector.words.map(\.start), [20.25, 20.75, 21.0, 24.75, 25.0])
        XCTAssertEqual(collector.words.map(\.end), [20.75, 21.0, 21.25, 25.0, 25.25])
    }

    func testSpeechUtteranceCollector_Add_When_WordHasTimeZero_Then_NoWordBeginsBeforeTheOneAhead() {
        var collector = SpeechUtteranceCollector()

        collector.add([segment("Hi", 0, 0.5), segment("there.", 0.25, 0.25)])
        collector.add([segment("So", 0, 2.0), segment("then", 1.0, 0.25)])

        XCTAssertEqual(collector.words.map(\.start), [0, 0.5, 0.5, 2.0])
        XCTAssertTrue(collector.words.allSatisfy { $0.end >= $0.start })
    }

    func testSpeechUtteranceCollector_Add_When_LastWordHasTimeZero_Then_UtteranceKept() {
        var collector = SpeechUtteranceCollector()
        let second = [segment("And", 6.0), segment("then.", 0)]

        collector.add([segment("We", 4.0), segment("begin.", 4.3)])
        collector.add(second)
        collector.add(second)

        XCTAssertEqual(collector.words.map(\.text), ["We", "begin.", "And", "then."])
        XCTAssertEqual(collector.words.map(\.start), [4.0, 4.3, 6.0, 6.3])
    }

    // MARK: - Audio

    /// A stereo 44.1 kHz file whose sample values rise from 0 to 1, so a sample tells where in the file it is from.
    private func makeRampFile(seconds: Double) throws -> URL {
        let url = directory.appendingPathComponent("ramp.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for channel in 0..<2 {
            let samples = try XCTUnwrap(buffer.floatChannelData?[channel])
            for frame in 0..<Int(frames) {
                samples[frame] = Float(frame) / Float(frames)
            }
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }

    /// A read is this much short at most: what the converter holds back.
    private let heldBackFrames = 1600.0

    private func makeReader(seconds: Double = 10) throws -> LookAheadAudioReader {
        try LookAheadAudioReader(file: try makeRampFile(seconds: seconds), format: LookAheadAudioReader.speechFormat)
    }

    func testLookAheadAudioReader_Duration() async throws {
        let file = try makeRampFile(seconds: 10)

        let duration = await LookAheadAudioReader.duration(of: file)
        let missing = await LookAheadAudioReader.duration(of: directory.appendingPathComponent("missing.mp3"))

        XCTAssertEqual(try XCTUnwrap(duration), 10, accuracy: 0.01)
        XCTAssertNil(missing)
    }

    func testLookAheadAudioReader_Read_ReturnsAudioFromThePositionAsked() throws {
        let reader = try makeReader()

        reader.seek(to: 4)
        let read = try reader.readSamples(seconds: 2)

        XCTAssertEqual(Double(read.count), 32_000 - heldBackFrames / 2, accuracy: heldBackFrames / 2)
        // The ramp is at 0.4 four seconds in, and rises by 0.1 a second.
        XCTAssertEqual(read[1600], 0.41, accuracy: 0.005)
        XCTAssertEqual(read[16_000], 0.5, accuracy: 0.005)
    }

    func testLookAheadAudioReader_Read_When_ReadsFollowOneAnother_Then_NoGap() throws {
        let reader = try makeReader()

        reader.seek(to: 0)
        let first = try reader.readSamples(seconds: 5)
        let second = try reader.readSamples(seconds: 5)

        XCTAssertEqual(Double(first.count + second.count), 160_000 - heldBackFrames / 2, accuracy: heldBackFrames / 2)
        // One sample of the ramp apart.
        XCTAssertEqual(try XCTUnwrap(second.first) - (try XCTUnwrap(first.last)), 1.0 / 160_000, accuracy: 1e-5)
        XCTAssertEqual(second[16_000 - first.count + 80_000], 0.6, accuracy: 0.005)
    }

    func testLookAheadAudioReader_Read_When_AtEndOfFile_Then_ShortThenEmpty() throws {
        let reader = try makeReader()

        reader.seek(to: 9)
        let last = try reader.readSamples(seconds: 5)
        let afterEnd = try reader.readSamples(seconds: 5)

        XCTAssertEqual(Double(last.count), 16_000 - heldBackFrames / 2, accuracy: heldBackFrames / 2)
        XCTAssertTrue(afterEnd.isEmpty)
    }

    func testLookAheadAudioReader_QuietTime_FindsTheSilence() async throws {
        // Loud, with half a second of silence that starts six seconds in.
        let url = directory.appendingPathComponent("tone.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441_000))
        buffer.frameLength = 441_000
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for frame in 0..<441_000 {
            let isSilent = (6 * 44_100..<Int(6.5 * 44_100)).contains(frame)
            samples[frame] = isSilent ? 0 : 0.5 * sin(Float(frame) * 0.06)
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)

        let quiet = await LookAheadAudioReader.quietTime(in: 2..<9, of: url)
        let unreadable = await LookAheadAudioReader.quietTime(in: 2..<9, of: directory.appendingPathComponent("missing.mp3"))

        XCTAssertTrue((6.0...6.5).contains(quiet), "quiet at \(quiet)")
        XCTAssertEqual(unreadable, 9)
    }
}
