import XCTest

@MainActor
final class AppBackupTests: XCTestCase {
    private let defaults = MemoryDefaults()
    private let storageKeys = [
        "classical_radio_subscriptions_v1",
        "classical_radio_favorite_tracks_v1",
        "classical_radio_favorite_episodes_v1"
    ]
    private var fileURL: URL!

    override func setUp() async throws {
        storageKeys.forEach(defaults.removeObject(forKey:))
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("TrackHistory.json")
    }

    override func tearDown() async throws {
        storageKeys.forEach(defaults.removeObject(forKey:))
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    func testAppBackup_Encoded_ReadsBackTheSame() throws {
        var backup = AppBackup()
        backup.exportedAt = Date(timeIntervalSince1970: 1_800_000_000)
        backup.subscriptions = [Subscription(name: "A", urlString: "https://radio.example/a", type: .radio)]
        backup.favoriteTracks = [FavoriteTrack(rawTitle: "Bach - Air", stationName: "A")]
        backup.trackHistory = [TrackHistoryEntry(title: "Bach - Air", stationID: UUID(), stationName: "A")]

        let restored = try AppBackup(data: backup.encoded())

        XCTAssertEqual(restored, backup)
        XCTAssertEqual(restored.version, AppBackup.currentVersion)
        XCTAssertEqual(backup.fileName, "ClassicalRadio-备份-2027-01-15.json")
    }

    func testAppBackup_Encoded_KeepsTheIntroductionTheUserWrote() throws {
        var station = Subscription(name: "A", urlString: "https://radio.example/a", type: .radio)
        station.summary = "我写的介绍"
        var backup = AppBackup()
        backup.subscriptions = [station]

        XCTAssertEqual(try AppBackup(data: backup.encoded()).subscriptions.first?.summary, "我写的介绍")
    }

    /// A file saved before introductions could be written has no such field.
    func testAppBackup_Init_ReadsAFileFromAnOlderVersion() throws {
        let old = """
        {"version":1,"exportedAt":780000000,"subscriptions":[{"id":"\(UUID().uuidString)","name":"A",\
        "urlString":"https://radio.example/a","type":"radio","dateAdded":780000000}],\
        "favoriteTracks":[],"favoriteEpisodes":[],"trackHistory":[],"podcastQueue":[],"podcastHistory":[]}
        """

        let backup = try AppBackup(data: Data(old.utf8))

        XCTAssertEqual(backup.subscriptions.map(\.name), ["A"])
        XCTAssertNil(backup.subscriptions[0].summary)
    }

    func testSubscriptionStore_Restore_TakesTheIntroductionUnlessOneIsWrittenHere() throws {
        let store = SubscriptionStore(defaults: defaults)
        let plain = try XCTUnwrap(store.subscriptions.first { $0.name == "Radio Swiss Classic" })
        let written = try XCTUnwrap(store.subscriptions.first { $0.name == "DR P2" })
        store.setSummary("这里写的", for: written.id)
        var fromBackup = [plain, written, Subscription(name: "新台", urlString: "https://radio.example/new", type: .radio)]
        fromBackup[0].summary = "备份里写的"
        fromBackup[1].summary = "备份里另一句"
        fromBackup[2].summary = "新台的介绍"

        _ = store.restore(fromBackup)

        let restarted = SubscriptionStore(defaults: defaults)
        XCTAssertEqual(restarted.subscription(id: plain.id)?.summary, "备份里写的")
        XCTAssertEqual(restarted.subscription(id: written.id)?.summary, "这里写的")
        XCTAssertEqual(restarted.subscriptions.last?.summary, "新台的介绍")
    }

    func testAppBackup_Init_RejectsOtherFiles() {
        XCTAssertThrowsError(try AppBackup(data: Data("{\"hello\":1}".utf8)))
    }

    func testSubscriptionStore_Restore() throws {
        let store = SubscriptionStore(defaults: defaults)
        let builtIn = try XCTUnwrap(store.subscriptions.first { $0.name == "Radio Swiss Classic" })
        let count = store.subscriptions.count
        let sameAddress = Subscription(name: "Swiss", urlString: builtIn.urlString, type: .radio)
        let new = Subscription(name: "新台", urlString: "https://radio.example/new", type: .radio)

        let (added, ids) = store.restore([sameAddress, new])

        XCTAssertEqual(added, [new])
        XCTAssertEqual(ids, [sameAddress.id: builtIn.id, new.id: new.id])
        XCTAssertEqual(SubscriptionStore(defaults: defaults).subscriptions.count, count + 1)
        XCTAssertEqual(store.subscription(id: builtIn.id)?.name, "Radio Swiss Classic")
    }

    func testAppBackup_Remapped_FollowsTheStationHere() {
        let old = UUID()
        let here = UUID()
        var backup = AppBackup()
        backup.trackHistory = [TrackHistoryEntry(title: "T", stationID: old, stationName: "A")]
        backup.favoriteEpisodes = [FavoriteEpisode(subscriptionID: old, podcastName: "P", episode: makeEpisode("1"))]

        let remapped = backup.remapped([old: here])

        XCTAssertEqual(remapped.trackHistory.map(\.stationID), [here])
        XCTAssertEqual(remapped.trackHistory.map(\.id), backup.trackHistory.map(\.id))
        XCTAssertEqual(remapped.favoriteEpisodes.map(\.subscriptionID), [here])
    }

    func testTrackHistoryStore_Restore() {
        let station = UUID()
        let store = TrackHistoryStore(fileURL: fileURL)
        store.add(title: "Here", stationID: station, stationName: "A", at: Date(timeIntervalSince1970: 200))
        let known = store.entries[0]
        let older = TrackHistoryEntry(title: "Older", stationID: station, stationName: "A", timestamp: Date(timeIntervalSince1970: 100))
        let newer = TrackHistoryEntry(title: "Newer", stationID: station, stationName: "A", timestamp: Date(timeIntervalSince1970: 300))

        let added = store.restore([known, older, newer])

        XCTAssertEqual(added, 2)
        XCTAssertEqual(TrackHistoryStore(fileURL: fileURL).entries.map(\.title), ["Newer", "Here", "Older"])
    }

    func testFavoriteStores_Restore_SkipWhatIsSaved() {
        let podcast = UUID()
        let tracks = FavoriteTrackStore(defaults: defaults)
        tracks.toggleFavorite(rawTitle: "Bach - Air", stationName: "A")
        let episodes = FavoriteEpisodeStore(defaults: defaults)
        episodes.toggleFavorite(subscriptionID: podcast, podcastName: "P", episode: makeEpisode("1"))

        let addedTracks = tracks.restore([
            FavoriteTrack(rawTitle: "bach - air", stationName: "A"),
            FavoriteTrack(rawTitle: "Satie - Gymnopédie", stationName: "A")
        ])
        let addedEpisodes = episodes.restore([
            FavoriteEpisode(subscriptionID: podcast, podcastName: "P", episode: makeEpisode("1")),
            FavoriteEpisode(subscriptionID: podcast, podcastName: "P", episode: makeEpisode("2"))
        ])

        XCTAssertEqual(addedTracks, 1)
        XCTAssertEqual(FavoriteTrackStore(defaults: defaults).tracks.count, 2)
        XCTAssertEqual(addedEpisodes, 1)
        XCTAssertEqual(FavoriteEpisodeStore(defaults: defaults).episodes.count, 2)
    }

    private func makeEpisode(_ id: String) -> Episode {
        Episode(
            id: id,
            title: "Episode \(id)",
            audioURL: URL(string: "https://pod.example/\(id).mp3")!,
            pubDate: nil,
            durationText: "",
            summary: nil,
            artworkURL: nil
        )
    }
}
