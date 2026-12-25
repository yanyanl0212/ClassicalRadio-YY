import SwiftUI

/// 收藏的播客单集：点击播放，左滑或点红心取消收藏
struct FavoriteEpisodesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteEpisodeStore.shared

    var body: some View {
        NavigationStack {
            Group {
                if favorites.episodes.isEmpty {
                    ContentUnavailableView {
                        Label("还没有收藏的单集", systemImage: "heart")
                    } description: {
                        Text("播放时点标题右边的红心，或在单集列表里长按某一期，就能收藏。")
                    }
                } else {
                    List {
                        ForEach(favorites.episodes) { favorite in
                            row(for: favorite)
                        }
                        .onDelete { offsets in
                            favorites.delete(at: offsets)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("收藏的单集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
    }

    private func row(for favorite: FavoriteEpisode) -> some View {
        let isCurrent = player.currentItem?.subscriptionID == favorite.subscriptionID
            && player.currentItem?.episodeID == favorite.episode.id

        return HStack(spacing: 8) {
            Button {
                // Playing the current episode again would pause it.
                if !(isCurrent && player.isPlaying) {
                    player.playFavorite(favorite)
                }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: favorite.episode.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isCurrent ? AppTheme.podcastPrimary : AppTheme.textPrimary)
                        .lineLimit(2)
                    Text(verbatim: [favorite.podcastName, favorite.episode.metadataLine]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                favorites.toggleFavorite(
                    subscriptionID: favorite.subscriptionID,
                    podcastName: favorite.podcastName,
                    episode: favorite.episode
                )
            } label: {
                Image(systemName: "heart.fill")
                    .foregroundStyle(AppTheme.favoriteRed)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消收藏")
        }
    }
}
