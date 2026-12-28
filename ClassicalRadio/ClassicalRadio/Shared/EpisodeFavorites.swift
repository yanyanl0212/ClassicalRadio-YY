import Foundation
import Combine

/// A saved podcast episode. It holds the whole episode, so it still plays after the feed drops it.
struct FavoriteEpisode: Identifiable, Codable, Equatable {
    var id: UUID
    var subscriptionID: UUID
    var podcastName: String
    var episode: Episode
    var savedAt: Date

    init(
        id: UUID = UUID(),
        subscriptionID: UUID,
        podcastName: String,
        episode: Episode,
        savedAt: Date = Date()
    ) {
        self.id = id
        self.subscriptionID = subscriptionID
        self.podcastName = podcastName
        self.episode = episode
        self.savedAt = savedAt
    }
}

@MainActor
final class FavoriteEpisodeStore: ObservableObject {
    static let shared = FavoriteEpisodeStore()

    @Published private(set) var episodes: [FavoriteEpisode] = []

    private let storageKey = "classical_radio_favorite_episodes_v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    func isFavorited(subscriptionID: UUID, episodeID: String) -> Bool {
        episodes.contains { $0.subscriptionID == subscriptionID && $0.episode.id == episodeID }
    }

    func toggleFavorite(subscriptionID: UUID, podcastName: String, episode: Episode) {
        if isFavorited(subscriptionID: subscriptionID, episodeID: episode.id) {
            episodes.removeAll { $0.subscriptionID == subscriptionID && $0.episode.id == episode.id }
        } else {
            episodes.insert(
                FavoriteEpisode(subscriptionID: subscriptionID, podcastName: podcastName, episode: episode),
                at: 0
            )
        }
        save()
    }

    /// Adds the episodes of a backup that are not saved yet. Returns how many were added.
    @discardableResult
    func restore(_ backup: [FavoriteEpisode]) -> Int {
        let missing = backup.filter { !isFavorited(subscriptionID: $0.subscriptionID, episodeID: $0.episode.id) }
        episodes.append(contentsOf: missing)
        episodes.sort { $0.savedAt > $1.savedAt }
        save()
        return missing.count
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) {
            episodes.remove(at: index)
        }
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([FavoriteEpisode].self, from: data) else { return }
        episodes = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(episodes) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
