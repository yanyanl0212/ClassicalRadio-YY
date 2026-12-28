import Combine
import Foundation

/// The cover each podcast names in its feed. Kept, so it shows without reading the feed again.
@MainActor
final class PodcastCoverStore: ObservableObject {
    static let shared = PodcastCoverStore()

    @Published private(set) var urls: [UUID: URL] = [:]

    private let storageKey = "classical_radio_podcast_covers_v1"
    private var askedFeeds: Set<UUID> = []

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([UUID: URL].self, from: data) {
            urls = decoded
        }
    }

    func url(for podcastID: UUID) -> URL? {
        urls[podcastID]
    }

    /// A feed read without a cover in it keeps the one known before.
    func set(_ url: URL?, for podcastID: UUID) {
        guard let url, urls[podcastID] != url else { return }
        urls[podcastID] = url
        if let data = try? JSONEncoder().encode(urls) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// Reads the feed of each podcast whose cover is not known, so the list has it before the podcast is opened.
    /// Each feed is asked once while the app runs: one without a cover would be read again and again.
    /// A read that was cancelled does not count, or the podcasts after it would stay without a cover.
    func fetchMissing(for podcasts: [Subscription]) async {
        for podcast in podcasts where urls[podcast.id] == nil && !askedFeeds.contains(podcast.id) {
            let feed = try? await RSSFeedService.shared.fetchFeed(from: podcast.urlString)
            guard !Task.isCancelled else { return }
            askedFeeds.insert(podcast.id)
            set(feed?.artworkURL, for: podcast.id)
        }
    }
}
