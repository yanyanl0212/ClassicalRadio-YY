import XCTest

@MainActor
final class LookAheadSessionTests: XCTestCase {
    private var directory: URL!
    private var audioFile: URL!
    private let episode = URL(string: "https://podcast.example/1.mp3")!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        audioFile = directory.appendingPathComponent("audio.mp3")
        try Data(count: 64).write(to: audioFile)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Answers every request with one word at the start of the range, or fails. Answers nothing while held.
    private final class FakeEngine: LookAheadEngine, @unchecked Sendable {
        private let lock = NSLock()
        private var requestedRanges: [Range<Double>] = []
        private var failing = false
        private var held = false

        var requested: [Range<Double>] { lock.withLock { requestedRanges } }

        func setFailing(_ failing: Bool) {
            lock.withLock { self.failing = failing }
        }

        func setHeld(_ held: Bool) {
            lock.withLock { self.held = held }
        }

        func recognize(
            file: URL,
            range: Range<Double>,
            onPiece: @escaping @Sendable (LookAheadPiece) async -> Void
        ) async throws {
            let fails = lock.withLock { () -> Bool in
                requestedRanges.append(range)
                return failing
            }
            if fails {
                throw URLError(.unknown)
            }
            while lock.withLock({ held }) {
                try await Task.sleep(for: .milliseconds(5))
            }
            let word = TimedWord(text: "At \(Int(range.lowerBound)).", start: range.lowerBound, end: range.lowerBound + 1)
            await onPiece(LookAheadPiece(range: range, words: [word]))
        }
    }

    private func makeSession(engine: FakeEngine) -> LookAheadSession {
        LookAheadSession(
            file: audioFile,
            audioURL: episode,
            duration: 3600,
            language: .english,
            engine: engine,
            store: LookAheadStore(directory: directory.appendingPathComponent("store"), limitBytes: 1_000_000)
        )
    }

    private func wait(for condition: @escaping () -> Bool, _ message: String, line: UInt = #line) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), message, line: line)
    }

    func testLookAheadSession_Schedule_RecognizesAheadOfPlayback() async {
        let engine = FakeEngine()
        let session = makeSession(engine: engine)
        var updates = 0
        session.onUpdate = { updates += 1 }

        session.schedule(at: 0)
        await wait(for: { engine.requested.count == 1 && updates == 1 }, "first stretch")
        session.schedule(at: 1)
        await wait(for: { updates == 2 }, "second stretch")
        session.schedule(at: 2)

        XCTAssertEqual(engine.requested, [0..<45, 45..<645])
        XCTAssertEqual(session.transcript.cues.map(\.text), ["At 0.", "At 45."])
        XCTAssertEqual(session.transcript.covered.ranges, [0..<645])
    }

    func testLookAheadSession_Init_LoadsWhatAnEarlierSessionRecognized() async {
        let first = makeSession(engine: FakeEngine())
        first.schedule(at: 0)
        await wait(for: { !first.transcript.cues.isEmpty }, "first session")

        let engine = FakeEngine()
        let second = makeSession(engine: engine)
        second.schedule(at: 5)

        XCTAssertEqual(second.transcript.cues.map(\.text), ["At 0."])
        XCTAssertEqual(second.transcript.covered.ranges, [0..<45])
        await wait(for: { engine.requested == [45..<645] }, "carries on where the first session stopped")
    }

    func testLookAheadSession_Schedule_When_PlaybackJumps_Then_RecognizesFromThere() async {
        let engine = FakeEngine()
        let session = makeSession(engine: engine)

        session.schedule(at: 0)
        session.schedule(at: 2000)
        await wait(for: { session.transcript.covered.contains(2000) }, "stretch at the new position")

        XCTAssertEqual(engine.requested.last, 2000..<2045)
        XCTAssertFalse(session.transcript.covered.contains(100))
    }

    func testLookAheadSession_Schedule_When_EngineSlowerThanPlayback_Then_StretchIsNotRestarted() async {
        let engine = FakeEngine()
        engine.setHeld(true)
        let session = makeSession(engine: engine)

        session.schedule(at: 0)
        await wait(for: { engine.requested.count == 1 }, "first stretch started")
        for position in stride(from: 5.0, through: 40, by: 5) {
            session.schedule(at: position)
        }
        engine.setHeld(false)
        await wait(for: { session.transcript.covered.contains(40) }, "first stretch done")

        XCTAssertEqual(engine.requested, [0..<45])
    }

    func testLookAheadSession_Schedule_When_FirstStretchFails_Then_ReportsFailure() async {
        let engine = FakeEngine()
        engine.setFailing(true)
        let session = makeSession(engine: engine)
        var failures = 0
        session.onFailure = { failures += 1 }

        session.schedule(at: 0)
        await wait(for: { failures == 1 }, "failure")

        XCTAssertTrue(session.transcript.covered.ranges.isEmpty)
    }

    func testLookAheadSession_Schedule_When_LaterStretchFails_Then_WaitsBeforeTryingAgain() async {
        let engine = FakeEngine()
        let session = makeSession(engine: engine)
        var failures = 0
        session.onFailure = { failures += 1 }
        session.schedule(at: 0)
        await wait(for: { session.transcript.covered.contains(10) }, "first stretch")

        engine.setFailing(true)
        session.schedule(at: 1)
        await wait(for: { engine.requested.count == 2 }, "second stretch")
        try? await Task.sleep(for: .milliseconds(50))
        session.schedule(at: 2)
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(engine.requested, [0..<45, 45..<645])
        XCTAssertEqual(failures, 0)
        XCTAssertEqual(session.transcript.covered.ranges, [0..<45])
    }

    func testLookAheadSession_Cancel_StopsReporting() async {
        let engine = FakeEngine()
        let session = makeSession(engine: engine)
        var updates = 0
        session.onUpdate = { updates += 1 }

        session.schedule(at: 0)
        session.cancel()
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(updates, 0)
    }
}
