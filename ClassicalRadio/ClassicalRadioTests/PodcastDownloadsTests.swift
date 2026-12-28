import XCTest

@MainActor
final class PodcastDownloadStoreTests: XCTestCase {
    /// Its own, so that two runs of the tests at once do not write over each other.
    private let suiteName = "ClassicalRadioTests-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private let storageKey = "classical_radio_downloaded_episodes_v1"
    private var cache: PodcastAudioCache!

    override func setUp() async throws {
        defaults.removeObject(forKey: storageKey)
        cache = PodcastAudioCache(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            limitBytes: 100
        )
    }

    override func tearDown() async throws {
        cache.deleteAll()
        defaults.removeObject(forKey: storageKey)
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testPodcastDownloadStore_Add_SurvivesRestart() throws {
        let store = PodcastDownloadStore(cache: cache, defaults: defaults)
        try add(1, bytes: 30, to: store)

        let restarted = PodcastDownloadStore(cache: cache, defaults: defaults)

        XCTAssertEqual(restarted.episodes, store.episodes)
        XCTAssertEqual(restarted.totalBytes, 30)
        XCTAssertTrue(restarted.isDownloaded(makeEntry(1).episode))
    }

    func testPodcastDownloadStore_Add_DropsEpisodesDeletedByTheLimit() throws {
        let store = PodcastDownloadStore(cache: cache, defaults: defaults)
        try add(1, bytes: 60, to: store)
        try add(2, bytes: 60, to: store)

        XCTAssertEqual(store.episodes.map(\.episode.id), ["2"])
        XCTAssertEqual(store.totalBytes, 60)
    }

    /// iOS can empty the caches folder on its own.
    func testPodcastDownloadStore_Refresh_DropsMissingFiles() throws {
        let store = PodcastDownloadStore(cache: cache, defaults: defaults)
        try add(1, bytes: 30, to: store)
        cache.deleteAll()

        store.refresh()

        XCTAssertTrue(store.episodes.isEmpty)
        XCTAssertEqual(store.totalBytes, 0)
    }

    func testPodcastDownloadStore_Download_ListedUntilCancelled() {
        let store = PodcastDownloadStore(cache: cache, defaults: defaults)
        store.download(makeEntry(1))
        store.download(makeEntry(1))
        XCTAssertEqual(store.downloading.map(\.episode.id), ["1"])

        store.cancelDownload(of: makeEntry(1).episode)

        XCTAssertTrue(store.downloading.isEmpty)
        XCTAssertTrue(store.progress.isEmpty)
    }

    func testPodcastDownloadStore_Download_ListsFinishedEpisode() async {
        let store = makeStore(statusCode: 200)
        store.download(makeEntry(1))

        await wait { store.downloading.isEmpty }

        XCTAssertEqual(store.episodes.map(\.episode.id), ["1"])
        XCTAssertNil(store.errorMessage)
    }

    func testPodcastDownloadStore_Download_ReportsErrorPage() async {
        let store = makeStore(statusCode: 404)
        store.download(makeEntry(1))

        await wait { store.downloading.isEmpty }

        XCTAssertTrue(store.episodes.isEmpty)
        XCTAssertEqual(store.errorMessage, "下载失败：HTTP 404")
    }

    func testPodcastDownloadStore_Download_FetchesAgainWhenFileIsGone() async throws {
        let store = makeStore(statusCode: 200)
        try add(1, bytes: 30, to: store)
        cache.deleteAll()

        store.download(makeEntry(1))
        XCTAssertEqual(store.downloading.count, 1)
        await wait { store.downloading.isEmpty }

        XCTAssertEqual(store.episodes.count, 1)
        XCTAssertTrue(cache.contains(makeEntry(1).id))
    }

    private func makeStore(statusCode: Int) -> PodcastDownloadStore {
        EpisodeStub.statusCode = statusCode
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EpisodeStub.self]
        return PodcastDownloadStore(cache: cache, configuration: configuration, defaults: defaults)
    }

    private func wait(until condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(condition())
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

private final class EpisodeStub: URLProtocol {
    nonisolated(unsafe) static var statusCode = 200

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(count: 50))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
