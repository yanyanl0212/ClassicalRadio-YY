import XCTest

@MainActor
final class PodcastDownloadStoreTests: XCTestCase {
    private let storageKey = "classical_radio_downloaded_episodes_v1"
    private var cache: PodcastAudioCache!

    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: storageKey)
        cache = PodcastAudioCache(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            limitBytes: 100
        )
    }

    override func tearDown() async throws {
        cache.deleteAll()
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    func testPodcastDownloadStore_Add_SurvivesRestart() throws {
        let store = PodcastDownloadStore(cache: cache)
        try add(1, bytes: 30, to: store)

        let restarted = PodcastDownloadStore(cache: cache)

        XCTAssertEqual(restarted.episodes, store.episodes)
        XCTAssertEqual(restarted.totalBytes, 30)
        XCTAssertTrue(restarted.isDownloaded(makeEntry(1).episode))
    }

    func testPodcastDownloadStore_Add_DropsEpisodesDeletedByTheLimit() throws {
        let store = PodcastDownloadStore(cache: cache)
        try add(1, bytes: 60, to: store)
        try add(2, bytes: 60, to: store)

        XCTAssertEqual(store.episodes.map(\.episode.id), ["2"])
        XCTAssertEqual(store.totalBytes, 60)
    }

    /// iOS can empty the caches folder on its own.
    func testPodcastDownloadStore_Refresh_DropsMissingFiles() throws {
        let store = PodcastDownloadStore(cache: cache)
        try add(1, bytes: 30, to: store)
        cache.deleteAll()

        store.refresh()

        XCTAssertTrue(store.episodes.isEmpty)
        XCTAssertEqual(store.totalBytes, 0)
    }

    func testPodcastDownloadStore_Download_ListedUntilCancelled() {
        let store = PodcastDownloadStore(cache: cache)
        store.download(makeEntry(1))
        store.download(makeEntry(1))
        XCTAssertEqual(store.downloading.map(\.episode.id), ["1"])

        store.cancelDownload(of: makeEntry(1).episode)

        XCTAssertTrue(store.downloading.isEmpty)
        XCTAssertTrue(store.progress.isEmpty)
    }

    private func add(_ number: Int, bytes: Int, to store: PodcastDownloadStore) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(count: bytes).write(to: file)
        let entry = makeEntry(number)
        _ = try cache.store(file, for: entry.id)
        store.add(entry)
    }

    private func makeEntry(_ number: Int) -> DownloadedEpisode {
        DownloadedEpisode(
            subscriptionID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            podcastName: "A",
            episode: Episode(
                id: "\(number)",
                title: "第 \(number) 期",
                audioURL: URL(string: "https://podcast.example/\(number).mp3")!,
                pubDate: nil,
                durationText: nil,
                summary: nil,
                artworkURL: nil
            )
        )
    }
}
