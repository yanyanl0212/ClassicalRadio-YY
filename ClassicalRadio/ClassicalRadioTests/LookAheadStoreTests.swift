import XCTest

final class LookAheadStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func episode(_ number: Int) -> URL {
        URL(string: "https://podcast.example/\(number).mp3")!
    }

    private func makeStore(limit: Int = 1_000_000) -> LookAheadStore {
        LookAheadStore(directory: directory, limitBytes: limit)
    }

    private func transcript(_ texts: [String] = ["Hello.", "World."]) -> LookAheadTranscript {
        var transcript = LookAheadTranscript()
        let cues = texts.enumerated().map { TranscriptCue(startTime: Double($0) * 5, endTime: Double($0) * 5 + 2, text: $1) }
        transcript.merge(cues, covering: 0..<30)
        return transcript
    }

    func testLookAheadStore_Load_ReturnsWhatWasSaved() {
        let saved = transcript()
        makeStore().save(saved, audioURL: episode(1), language: .english, audioBytes: 500)

        let loaded = makeStore().load(audioURL: episode(1), language: .english, audioBytes: 500)

        XCTAssertEqual(loaded.cues.map(\.text), ["Hello.", "World."])
        XCTAssertEqual(loaded.cues.map(\.startTime), saved.cues.map(\.startTime))
        XCTAssertEqual(loaded.cues.map(\.endTime), saved.cues.map(\.endTime))
        XCTAssertEqual(loaded.covered, saved.covered)
    }

    func testLookAheadStore_Load_ReturnsEmpty() throws {
        let store = makeStore()
        store.save(transcript(), audioURL: episode(1), language: .english, audioBytes: 500)
        let empty = LookAheadTranscript()

        XCTAssertEqual(store.load(audioURL: episode(1), language: .chinese, audioBytes: 500), empty, "When_OtherLanguage")
        XCTAssertEqual(store.load(audioURL: episode(2), language: .english, audioBytes: 500), empty, "When_OtherEpisode")
        XCTAssertEqual(store.load(audioURL: episode(1), language: .english, audioBytes: 501), empty, "When_AudioFileChanged")

        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        let stored = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(stored.contains("\"version\":1"))
        try Data(stored.replacingOccurrences(of: "\"version\":1", with: "\"version\":0").utf8).write(to: file)
        XCTAssertEqual(store.load(audioURL: episode(1), language: .english, audioBytes: 500), empty, "When_OtherVersion")
        try Data(stored.replacingOccurrences(of: "\"version\":1", with: "\"v\":1").utf8).write(to: file)
        XCTAssertEqual(store.load(audioURL: episode(1), language: .english, audioBytes: 500), empty, "When_NoVersion")

        try Data("not json".utf8).write(to: file)
        XCTAssertEqual(store.load(audioURL: episode(1), language: .english, audioBytes: 500), empty, "When_FileIsCorrupt")
    }

    func testLookAheadStore_Save_KeepsEachLanguageApart() {
        let store = makeStore()
        store.save(transcript(["Hello."]), audioURL: episode(1), language: .english, audioBytes: 500)
        store.save(transcript(["你好。"]), audioURL: episode(1), language: .chinese, audioBytes: 500)

        XCTAssertEqual(store.load(audioURL: episode(1), language: .english, audioBytes: 500).cues.map(\.text), ["Hello."])
        XCTAssertEqual(store.load(audioURL: episode(1), language: .chinese, audioBytes: 500).cues.map(\.text), ["你好。"])
    }

    func testLookAheadStore_Save_DeletesFileUsedLongestAgo() throws {
        makeStore().save(transcript(), audioURL: episode(1), language: .english, audioBytes: 500)
        let files = { try FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil) }
        let fileBytes = try XCTUnwrap(try files().first?.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        // Room for two files, not three.
        let store = makeStore(limit: fileBytes * 5 / 2)
        store.save(transcript(), audioURL: episode(2), language: .english, audioBytes: 500)
        for file in try files() {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: file.path)
        }
        // Reading episode 1 again makes episode 2 the one used longest ago.
        XCTAssertFalse(store.load(audioURL: episode(1), language: .english, audioBytes: 500).cues.isEmpty)

        store.save(transcript(), audioURL: episode(3), language: .english, audioBytes: 500)

        XCTAssertFalse(store.load(audioURL: episode(1), language: .english, audioBytes: 500).cues.isEmpty)
        XCTAssertTrue(store.load(audioURL: episode(2), language: .english, audioBytes: 500).cues.isEmpty)
        XCTAssertFalse(store.load(audioURL: episode(3), language: .english, audioBytes: 500).cues.isEmpty)
    }
}
