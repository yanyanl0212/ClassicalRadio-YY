import Foundation

/// What is worth keeping when the app is installed again. Audio files and caches are not part of it.
struct AppBackup: Codable, Equatable {
    /// Raise it when a field changes its meaning, so an older file can still be read.
    static let currentVersion = 1

    var version = AppBackup.currentVersion
    var exportedAt = Date()
    var subscriptions: [Subscription] = []
    var favoriteTracks: [FavoriteTrack] = []
    var favoriteEpisodes: [FavoriteEpisode] = []
    var trackHistory: [TrackHistoryEntry] = []
    var podcastQueue: [QueuedPodcastEpisode] = []
    var podcastHistory: [PodcastPlayHistoryEntry] = []

    var fileName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "ClassicalRadio-备份-\(formatter.string(from: exportedAt)).json"
    }

    init() {}

    init(data: Data) throws {
        self = try JSONDecoder().decode(AppBackup.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Points every entry at the station or podcast it now belongs to on this phone.
    func remapped(_ ids: [UUID: UUID]) -> AppBackup {
        var backup = self
        backup.favoriteEpisodes = favoriteEpisodes.map {
            var episode = $0
            episode.subscriptionID = ids[$0.subscriptionID] ?? $0.subscriptionID
            return episode
        }
        backup.trackHistory = trackHistory.map {
            TrackHistoryEntry(
                id: $0.id,
                title: $0.title,
                stationID: ids[$0.stationID] ?? $0.stationID,
                stationName: $0.stationName,
                timestamp: $0.timestamp,
                artworkURL: $0.artworkURL
            )
        }
        backup.podcastQueue = podcastQueue.map {
            var entry = $0
            entry.subscriptionID = ids[$0.subscriptionID] ?? $0.subscriptionID
            return entry
        }
        backup.podcastHistory = podcastHistory.map {
            var entry = $0
            entry.subscriptionID = ids[$0.subscriptionID] ?? $0.subscriptionID
            return entry
        }
        return backup
    }
}
