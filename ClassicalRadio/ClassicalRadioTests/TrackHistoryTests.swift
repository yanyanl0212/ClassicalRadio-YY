import XCTest

@MainActor
final class TrackHistoryTests: XCTestCase {
    private let stationA = UUID()
    private let stationB = UUID()
    private var fileURL: URL!

    override func setUp() async throws {
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("TrackHistory.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    func testTrackHistoryStore_Add_KeepsEntriesAfterRestart() {
        let store = TrackHistoryStore(fileURL: fileURL)
        store.add(title: "Bach - Air", stationID: stationA, stationName: "A")
        store.add(title: "Satie - Gymnopédie", stationID: stationB, stationName: "B")

        let restarted = TrackHistoryStore(fileURL: fileURL)

        XCTAssertEqual(restarted.entries.map(\.title), ["Satie - Gymnopédie", "Bach - Air"])
        XCTAssertEqual(restarted.entries(for: stationA).map(\.stationName), ["A"])
    }

    func testTrackHistoryStore_Add_SkipsRepeatedTitle() {
        let cases: [(name: String, station: UUID, title: String, want: Int)] = [
            ("When_SameStationSameTitle_Then_Skipped", stationA, "bach - air", 1),
            ("When_SameStationOtherTitle_Then_Added", stationA, "Bach - Toccata", 2),
            ("When_OtherStationSameTitle_Then_Added", stationB, "Bach - Air", 2)
        ]
        for testCase in cases {
            try? FileManager.default.removeItem(at: fileURL)
            let store = TrackHistoryStore(fileURL: fileURL)
            store.add(title: "Bach - Air", stationID: stationA, stationName: "A")

            store.add(title: testCase.title, stationID: testCase.station, stationName: "X")

            XCTAssertEqual(store.entries.count, testCase.want, testCase.name)
        }
    }

    func testTrackHistoryStore_Add_DropsOldestOfThatStation() {
        let store = TrackHistoryStore(fileURL: fileURL)
        store.add(title: "Other", stationID: stationB, stationName: "B")
        for index in 0...TrackHistoryStore.maxEntriesPerStation {
            store.add(title: "Track \(index)", stationID: stationA, stationName: "A")
        }

        let kept = store.entries(for: stationA)
        XCTAssertEqual(kept.count, TrackHistoryStore.maxEntriesPerStation)
        XCTAssertEqual(kept.first?.title, "Track \(TrackHistoryStore.maxEntriesPerStation)")
        XCTAssertEqual(kept.last?.title, "Track 1")
        XCTAssertEqual(store.entries(for: stationB).map(\.title), ["Other"])
    }

    func testTrackHistoryStore_Remove_ForgetsThatTrackAfterRestart() {
        let store = TrackHistoryStore(fileURL: fileURL)
        store.add(title: "Bach - Air", stationID: stationA, stationName: "A")
        store.add(title: "Satie - Gymnopédie", stationID: stationA, stationName: "A")

        store.remove(store.entries[0])

        XCTAssertEqual(store.entries.map(\.title), ["Bach - Air"])
        XCTAssertEqual(TrackHistoryStore(fileURL: fileURL).entries.map(\.title), ["Bach - Air"])
    }

    func testTrackHistoryStore_Clear() {
        let cases: [(name: String, station: UUID?, want: [String])] = [
            ("When_NoStation_Then_Everything", nil, []),
            ("When_AStation_Then_OnlyItsTracks", stationA, ["Satie - Gymnopédie"])
        ]
        for testCase in cases {
            try? FileManager.default.removeItem(at: fileURL)
            let store = TrackHistoryStore(fileURL: fileURL)
            store.add(title: "Bach - Air", stationID: stationA, stationName: "A")
            store.add(title: "Satie - Gymnopédie", stationID: stationB, stationName: "B")

            store.clear(stationID: testCase.station)

            XCTAssertEqual(store.entries.map(\.title), testCase.want, testCase.name)
            XCTAssertEqual(TrackHistoryStore(fileURL: fileURL).entries.map(\.title), testCase.want, testCase.name)
        }
    }

    func testTrackHistoryStore_Init_DropsPlayoutLabelsStoredEarlier() throws {
        let stored = [
            TrackHistoryEntry(title: "TR 2026 - Trailer", stationID: stationA, stationName: "A", timestamp: Date()),
            TrackHistoryEntry(title: "Bach - Air", stationID: stationA, stationName: "A", timestamp: Date())
        ]
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(stored).write(to: fileURL)

        let store = TrackHistoryStore(fileURL: fileURL)
        store.add(title: "Satie - Gymnopédie", stationID: stationA, stationName: "A")

        XCTAssertEqual(store.entries.map(\.title), ["Satie - Gymnopédie", "Bach - Air"])
        XCTAssertEqual(store.entries(for: stationA).map(\.title), ["Satie - Gymnopédie", "Bach - Air"])
        let onFile = try JSONDecoder().decode([TrackHistoryEntry].self, from: Data(contentsOf: fileURL))
        XCTAssertEqual(onFile.map(\.title), ["Satie - Gymnopédie", "Bach - Air"])
    }
}
