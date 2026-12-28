#if os(macOS)
import SwiftUI

/// The episodes that play next. A click plays one now, a drag changes the order.
struct MacQueuePanel: View {
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        if player.podcastQueue.isEmpty {
            ContentUnavailableView {
                Label("播放列表为空", systemImage: "list.bullet")
            } description: {
                Text("在单集列表里点某一期后面的加号，就排到这里。")
            }
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("接下来播放")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清空") {
                        player.clearPodcastQueue()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                List {
                    ForEach(player.podcastQueue) { entry in
                        MacRow(action: { player.playQueuedEpisode(entry) }) { _ in
                            MacRowText(
                                title: entry.episode.title,
                                detail: [entry.podcastName, entry.episode.durationText]
                                    .compactMap { $0 }
                                    .joined(separator: " · ")
                            )
                        } actions: { isHovered in
                            if isHovered {
                                Button {
                                    player.removeFromQueue(entry)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .help("从播放列表移除")
                            }
                        }
                        .contextMenu {
                            Button("播放") {
                                player.playQueuedEpisode(entry)
                            }
                            Button("从播放列表移除") {
                                player.removeFromQueue(entry)
                            }
                        }
                    }
                    .onMove(perform: player.moveQueueItems)
                }
            }
        }
    }
}
#endif
