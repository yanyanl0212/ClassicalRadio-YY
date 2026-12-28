#if os(macOS)
import SwiftUI

/// One episode. A click plays it. Under the pointer it offers the queue and play, and a right click the rest.
struct MacEpisodeRow: View {
    let episode: Episode
    let podcast: Subscription
    let onShowNotes: () -> Void

    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteEpisodeStore.shared

    private var isCurrent: Bool {
        player.currentItem?.isEpisode(episode.id, of: podcast.id) == true
    }

    private var queuePosition: Int? {
        player.queuePosition(subscriptionID: podcast.id, episodeID: episode.id)
    }

    var body: some View {
        let isSaved = favorites.isFavorited(subscriptionID: podcast.id, episodeID: episode.id)

        MacRow(highlight: isCurrent ? AppTheme.podcastRowHighlight : nil, action: play) { _ in
            MacEpisodeColumns(
                title: MacRowText(
                    title: episode.title,
                    detail: EpisodeNotesPayload(episode: episode, podcastName: podcast.name).previewText,
                    tint: isCurrent ? AppTheme.podcastPrimary : nil
                ),
                date: Text(verbatim: episode.formattedDate ?? "").foregroundStyle(.secondary),
                length: Text(verbatim: episode.durationText ?? "").foregroundStyle(.secondary),
                progress: progress
            )
        } actions: { isHovered in
            HStack(spacing: 10) {
                if isHovered || isCurrent {
                    if !isCurrent {
                        Button(action: addToQueue) {
                            Image(systemName: queuePosition == nil ? "plus" : "checkmark")
                        }
                        .help(queuePosition == nil ? "添加到播放列表" : "已在播放列表中")
                    }
                    Button(action: play) {
                        Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .help(isCurrent && player.isPlaying ? "暂停" : "播放")
                }
            }
            .frame(width: MacEpisodeColumns<Text>.actionsWidth, alignment: .trailing)
        }
        .contextMenu {
            Button(isCurrent && player.isPlaying ? "暂停" : "播放", action: play)
            if !isCurrent {
                Button("添加到播放列表", action: addToQueue)
                Button("插队到下一集") {
                    player.playNext(episode: episode, from: podcast)
                }
            }
            Divider()
            Button("查看单集介绍", action: onShowNotes)
            Button(isSaved ? "取消收藏" : "收藏单集") {
                favorites.toggleFavorite(subscriptionID: podcast.id, podcastName: podcast.name, episode: episode)
            }
        }
    }

    /// What the listener did with this episode, most pressing first.
    private var progress: Text {
        if isCurrent {
            return Text(player.isPlaying ? "正在播放" : "已暂停")
                .fontWeight(.semibold)
                .foregroundStyle(AppTheme.podcastPrimary)
        }
        if let queuePosition {
            return Text(queuePosition == 1 ? "下一集播放" : "队列 #\(queuePosition)")
                .foregroundStyle(AppTheme.podcastPrimary)
        }
        let heard = player.podcastPlayHistory.first { $0.subscriptionID == podcast.id && $0.episode.id == episode.id }
        if let position = heard?.resumePosition {
            return Text("听到 \(AudioPlayerManager.formatTime(position))")
                .fontWeight(.semibold)
                .foregroundStyle(AppTheme.podcastPrimary)
        }
        return Text(heard?.completed == true ? "已听完" : "")
            .foregroundStyle(.secondary)
    }

    private func play() {
        player.playEpisode(episode, from: podcast)
    }

    private func addToQueue() {
        player.appendToQueue(episode: episode, from: podcast)
    }
}
#endif
