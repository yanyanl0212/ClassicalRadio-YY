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
            List(favorites.episodes) { favorite in
                let isCurrent = player.currentItem?.isEpisode(favorite.episode.id, of: favorite.subscriptionID) == true

                MacRow(action: {
                    // Playing the current episode again would pause it.
                    if !(isCurrent && player.isPlaying) {
                        player.playFavorite(favorite)
                    }
                }) { _ in
                    MacRowText(
                        title: favorite.episode.title,
                        detail: [favorite.podcastName, favorite.episode.metadataLine]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · "),
                        tint: isCurrent ? AppTheme.podcastPrimary : nil
                    )
                } actions: { _ in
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

    var body: some View {
        if player.podcastPlayHistory.isEmpty {
            ContentUnavailableView {
                Label("还没有听过的播客", systemImage: "play.circle")
            } description: {
                Text("听过的单集会记在这里，点一下接着听。")
            }
        } else {
            List {
                ForEach(MacDay.group(player.podcastPlayHistory, by: \.playedAt), id: \.day) { day in
                    Section(MacDay.title(day.day)) {
                        ForEach(day.items) { entry in
                            row(for: entry)
                        }
                    }
                }
            }
        }
    }

    private func row(for entry: PodcastPlayHistoryEntry) -> some View {
        let isCurrent = player.currentItem?.isEpisode(entry.episode.id, of: entry.subscriptionID) == true

        return MacRow(action: {
            // Playing the current episode again would pause it.
            if !(isCurrent && player.isPlaying) {
                player.playFromHistory(entry)
            }
        }) { _ in
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.episode.title)
                    .fontWeight(.medium)
                    .foregroundStyle(isCurrent ? AppTheme.podcastPrimary : AppTheme.textPrimary)
                HStack(spacing: 4) {
                    Text(verbatim: entry.podcastName)
                    if entry.completed {
                        Text("· 听完了")
                    } else if let position = entry.resumePosition {
                        Text("· 听到 \(AudioPlayerManager.formatTime(position))")
                            .foregroundStyle(AppTheme.podcastPrimary)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        } actions: { _ in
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
        return day.formatted(.dateTime.month().day())
    }
}
#endif
