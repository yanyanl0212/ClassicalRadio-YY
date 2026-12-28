import XCTest

@MainActor
final class FavoriteEpisodeStoreTests: XCTestCase {
    /// Its own, so that two runs of the tests at once do not write over each other.
    private let suiteName = "ClassicalRadioTests-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private let storageKey = "classical_radio_favorite_episodes_v1"
    private let podcastID = UUID()

    override func setUp() async throws {
        defaults.removeObject(forKey: storageKey)
    }

    override func tearDown() async throws {
        defaults.removeObject(forKey: storageKey)
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testFavoriteEpisodeStore_ToggleFavorite_SurvivesRestart() {
        let store = FavoriteEpisodeStore(defaults: defaults)
        store.toggleFavorite(subscriptionID: podcastID, podcastName: "声东击西", episode: makeEpisode("1"))
        store.toggleFavorite(subscriptionID: podcastID, podcastName: "声东击西", episode: makeEpisode("2"))

        let restarted = FavoriteEpisodeStore(defaults: defaults)

        XCTAssertEqual(restarted.episodes, store.episodes)
        XCTAssertEqual(restarted.episodes.map(\.episode.id), ["2", "1"])
        XCTAssertEqual(restarted.episodes.first?.episode.audioURL, makeEpisode("2").audioURL)
    }

    func testFavoriteEpisodeStore_ToggleFavorite_TwiceRemoves() {
        let store = FavoriteEpisodeStore(defaults: defaults)
        store.toggleFavorite(subscriptionID: podcastID, podcastName: "A", episode: makeEpisode("1"))
        store.toggleFavorite(subscriptionID: podcastID, podcastName: "A", episode: makeEpisode("1"))

        XCTAssertTrue(FavoriteEpisodeStore(defaults: defaults).episodes.isEmpty)
    }

    /// Two podcasts can number their episodes the same way.
    func testFavoriteEpisodeStore_IsFavorited_SeparatesPodcasts() {
        let store = FavoriteEpisodeStore(defaults: defaults)
        store.toggleFavorite(subscriptionID: podcastID, podcastName: "A", episode: makeEpisode("1"))

        XCTAssertTrue(store.isFavorited(subscriptionID: podcastID, episodeID: "1"))
        XCTAssertFalse(store.isFavorited(subscriptionID: UUID(), episodeID: "1"))
    }

    func testFavoriteEpisodeStore_Delete() {
        let store = FavoriteEpisodeStore(defaults: defaults)
        for id in ["1", "2", "3"] {
            store.toggleFavorite(subscriptionID: podcastID, podcastName: "A", episode: makeEpisode(id))
        }

        store.delete(at: [0, 2])

        XCTAssertEqual(FavoriteEpisodeStore(defaults: defaults).episodes.map(\.episode.id), ["2"])
    }

    private func makeEpisode(_ id: String) -> Episode {
        Episode(
            id: id,
            title: "第 \(id) 期",
            audioURL: URL(string: "https://podcast.example/\(id).mp3")!,
            pubDate: Date(timeIntervalSince1970: 1_700_000_000),
            durationText: "45 分钟",
            summary: nil,
            artworkURL: nil
        )
    }
}
