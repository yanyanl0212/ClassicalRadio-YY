import XCTest

@MainActor
final class RadioRecorderTests: XCTestCase {
    private let defaults = MemoryDefaults()
    private let storageKey = "classical_radio_recordings_v1"
    private let station = URL(string: "https://radio.example/live")!
    private var directory: URL!

    override func setUp() async throws {
        defaults.removeObject(forKey: storageKey)
        StationStub.contentType = "audio/mpeg"
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removeObject(forKey: storageKey)
    }

    func testRadioRecorder_Stop_KeepsAudioAfterRestart() async throws {
        let cases: [(name: String, contentType: String, want: String)] = [
            ("When_MP3_Then_MP3File", "audio/mpeg", "mp3"),
            ("When_AAC_Then_AACFile", "audio/aacp", "aac")
        ]
        for testCase in cases {
            defaults.removeObject(forKey: storageKey)
            StationStub.contentType = testCase.contentType
            let recorder = makeRecorder()

            recorder.start(stationID: UUID(), stationName: "A", url: station)
            await wait(for: testCase.name) { recorder.recordings.count == 1 }
            recorder.stop()
            await wait(for: testCase.name) { recorder.recordings.first?.duration != nil }

            XCTAssertNil(recorder.startedAt, testCase.name)
            let saved = try XCTUnwrap(makeRecorder().recordings.first, testCase.name)
            let file = directory.appendingPathComponent(saved.fileName)
            XCTAssertEqual(file.pathExtension, testCase.want, testCase.name)
            XCTAssertEqual(try Data(contentsOf: file), StationStub.audio, testCase.name)
        }
    }

    func testRadioRecorder_Start_StopsAtTheTimeLimit() async {
        let recorder = makeRecorder(maxDuration: 0.3)
        recorder.start(stationID: UUID(), stationName: "A", url: station)

        await wait(for: "time limit") { recorder.startedAt == nil }

        XCTAssertNil(recorder.errorMessage)
        XCTAssertEqual(recorder.recordings.count, 1)
    }

    func testRadioRecorder_Start_ReportsPageInsteadOfAudio() async {
        StationStub.contentType = "text/html"
        let recorder = makeRecorder()
        recorder.start(stationID: UUID(), stationName: "A", url: station)

        await wait(for: "error") { recorder.errorMessage != nil }

        XCTAssertNil(recorder.startedAt)
        XCTAssertTrue(recorder.recordings.isEmpty)
    }

    func testRadioRecorder_Delete_RemovesFile() async throws {
        let recorder = makeRecorder()
        recorder.start(stationID: UUID(), stationName: "A", url: station)
        await wait(for: "recording") { recorder.recordings.count == 1 }
        recorder.stop()
        let recording = try XCTUnwrap(recorder.recordings.first)

        recorder.delete(recording)

        XCTAssertFalse(FileManager.default.fileExists(atPath: recorder.fileURL(for: recording).path))
        XCTAssertTrue(makeRecorder().recordings.isEmpty)
    }

    func testRadioRecorder_Toggle_StartsThenStops() async {
        let recorder = makeRecorder()
        let item = PlaybackItem.live(subscriptionID: UUID(), name: "A", url: station)
        XCTAssertFalse(recorder.canToggle(isPlaying: false))
        XCTAssertTrue(recorder.canToggle(isPlaying: true))

        recorder.toggle(station: item)
        await wait(for: "recording") { recorder.recordings.count == 1 }

        XCTAssertEqual(recorder.recordings.first?.stationName, "A")
        XCTAssertTrue(recorder.canToggle(isPlaying: false))

        recorder.toggle(station: item)

        XCTAssertNil(recorder.startedAt)
    }

    private func makeRecorder(maxDuration: TimeInterval = 60) -> RadioRecorder {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StationStub.self]
        return RadioRecorder(
            directory: directory, configuration: configuration, maxDuration: maxDuration, defaults: defaults
        )
    }

    private func wait(for name: String, until condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(condition(), name)
    }
}

/// A station that sends one piece of audio and stays connected.
private final class StationStub: URLProtocol {
    nonisolated(unsafe) static var contentType = "audio/mpeg"
    static let audio = Data(repeating: 7, count: 4096)

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": Self.contentType]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.audio)
    }

    override func stopLoading() {}
}
