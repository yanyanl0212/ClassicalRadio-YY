import Foundation

/// Reading a backup out of the app and putting one back, in the words both the phone and the Mac show.
@MainActor
extension AppBackup {
    #if os(iOS)
    private static let deviceName = "手机"
    #else
    private static let deviceName = "电脑"
    #endif

    /// Said before a restore: nothing here is replaced.
    static let keepsWhatIsHere = "\(deviceName)上已有的会留着，只加进没有的。"

    static let couldNotSave = "备份没存下来，换个位置再试。"

    /// What the app holds now.
    init(store: SubscriptionStore, player: AudioPlayerManager) {
        self.init()
        subscriptions = store.subscriptions
        favoriteTracks = FavoriteTrackStore.shared.tracks
        favoriteEpisodes = FavoriteEpisodeStore.shared.episodes
        trackHistory = TrackHistoryStore.shared.entries
        podcastQueue = player.podcastQueue
        podcastHistory = player.podcastPlayHistory
    }

    var summary: String {
        let counts: [(Int, String)] = [
            (subscriptions.filter { $0.type == .radio }.count, "个电台"),
            (subscriptions.filter { $0.type == .podcast }.count, "个播客"),
            (favoriteTracks.count, "首收藏曲目"),
            (favoriteEpisodes.count, "集收藏"),
            (trackHistory.count, "首听过的曲目"),
            (podcastHistory.count, "集听过的播客")
        ]
        let date = exportedAt.formatted(.dateTime.month().day())
        return "\(date)的备份\n" + counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: "、")
    }

    /// Adds what is not in the app yet. Returns what was added, in words.
    func restore(into store: SubscriptionStore, player: AudioPlayerManager) -> String {
        let (added, ids) = store.restore(subscriptions)
        let remapped = remapped(ids)
        let counts: [(Int, String)] = [
            (added.filter { $0.type == .radio }.count, "个电台"),
            (added.filter { $0.type == .podcast }.count, "个播客"),
            (FavoriteTrackStore.shared.restore(remapped.favoriteTracks), "首收藏曲目"),
            (FavoriteEpisodeStore.shared.restore(remapped.favoriteEpisodes), "集收藏"),
            (TrackHistoryStore.shared.restore(remapped.trackHistory), "首听过的曲目"),
            (player.restore(queue: remapped.podcastQueue, history: remapped.podcastHistory), "集听过的播客")
        ]
        let parts = counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return parts.isEmpty ? "备份里的东西\(Self.deviceName)上都有了。" : "新增 " + parts.joined(separator: "、")
    }

    /// Reads the file the user chose.
    nonisolated init(fileAt url: URL) throws {
        // A file the user picked is outside the app's own folder.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        try self.init(data: Data(contentsOf: url))
    }
}
