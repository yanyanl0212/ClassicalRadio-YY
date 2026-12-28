#if os(macOS)
import SwiftUI

/// The saved podcast episodes. A click plays one.
struct MacFavoriteEpisodesPage: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteEpisodeStore.shared

    var body: some View {
        if favorites.episodes.isEmpty {
            ContentUnavailableView {
                Label("还没有收藏的单集", systemImage: "heart")
            } description: {
                Text("播放时点标题右边的红心，或在单集列表里右键某一期，就能收藏。")
            }
        } else {
            List {
                MacMineHeader()
                ForEach(favorites.episodes, content: row)
            }
        }
    }

    private func row(for favorite: FavoriteEpisode) -> some View {
        let isCurrent = player.currentItem?.isEpisode(favorite.episode.id, of: favorite.subscriptionID) == true

        return MacMineRow(
            cover: MacDay.cover(of: favorite.episode, podcastName: favorite.podcastName, podcastID: favorite.subscriptionID),
            title: favorite.episode.title,
            detail: favorite.episode.metadataLine,
            tint: isCurrent ? AppTheme.podcastPrimary : nil,
            source: favorite.podcastName,
            time: MacDay.date(favorite.savedAt),
            action: {
                // Playing the current episode again would pause it.
                if !(isCurrent && player.isPlaying) {
                    player.playFavorite(favorite)
                }
            }
        ) { _ in
            MacHeartButton(isSaved: true, label: "取消收藏") {
                remove(favorite)
            }
        }
        .contextMenu {
            Button("取消收藏") {
                remove(favorite)
            }
        }
    }

    private func remove(_ favorite: FavoriteEpisode) {
        favorites.toggleFavorite(
            subscriptionID: favorite.subscriptionID,
            podcastName: favorite.podcastName,
            episode: favorite.episode
        )
    }
}

/// The podcast episodes heard, by day. A click goes on from where the listener stopped.
struct MacPodcastHistoryPage: View {
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isConfirmingClear = false

    var body: some View {
        if player.podcastPlayHistory.isEmpty {
            ContentUnavailableView {
                Label("还没有听过的播客", systemImage: "play.circle")
            } description: {
                Text("听过的单集会记在这里，点一下接着听。")
            }
        } else {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button("清空") {
                        isConfirmingClear = true
                    }
                }
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                List {
                    MacMineHeader()
                    ForEach(MacDay.group(player.podcastPlayHistory, by: \.playedAt), id: \.day) { day in
                        Section(MacDay.title(day.day)) {
                            ForEach(day.items) { entry in
                                row(for: entry)
                            }
                        }
                    }
                }
            }
            .alert("清空听过的播客？", isPresented: $isConfirmingClear) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    player.clearPodcastHistory()
                }
            } message: {
                Text("每一集听到哪里也会一起忘掉。收藏的单集会保留。")
            }
        }
    }

    private func row(for entry: PodcastPlayHistoryEntry) -> some View {
        let isCurrent = player.currentItem?.isEpisode(entry.episode.id, of: entry.subscriptionID) == true

        let position = entry.completed ? nil : entry.resumePosition

        return MacMineRow(
            cover: MacDay.cover(of: entry.episode, podcastName: entry.podcastName, podcastID: entry.subscriptionID),
            title: entry.episode.title,
            detail: entry.completed ? "听完了" : position.map { "听到 \(AudioPlayerManager.formatTime($0))" } ?? "",
            tint: isCurrent ? AppTheme.podcastPrimary : nil,
            detailTint: position == nil ? nil : AppTheme.podcastPrimary,
            source: entry.podcastName,
            time: MacDay.time(entry.playedAt),
            action: {
                // Playing the current episode again would pause it.
                if !(isCurrent && player.isPlaying) {
                    player.playFromHistory(entry)
                }
            }
        ) { _ in
        }
        .contextMenu {
            Button("删除") {
                player.removeFromHistory(entry)
            }
        }
    }
}

/// Lists that go by day: today, yesterday, then the date.
enum MacDay {
    static func group<Item>(_ items: [Item], by date: (Item) -> Date) -> [(day: Date, items: [Item])] {
        Dictionary(grouping: items) { Calendar.current.startOfDay(for: date($0)) }
            .sorted { $0.key > $1.key }
            .map { (day: $0.key, items: $0.value) }
    }

    static func title(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) {
            return "今天"
        }
        if Calendar.current.isDateInYesterday(day) {
            return "昨天"
        }
        return date(day)
    }

    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.month().day())
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
    }

    @MainActor
    static func cover(of episode: Episode, podcastName: String, podcastID: UUID) -> Cover {
        .podcast(
            name: podcastName,
            episodeImage: episode.artworkURL,
            podcastImage: PodcastCoverStore.shared.url(for: podcastID)
        )
    }
}
#endif
