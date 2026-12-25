import SwiftUI

/// 听过的播客单集，按天排：点击接着听，左滑删除
struct PodcastHistoryList: View {
    @EnvironmentObject private var player: AudioPlayerManager

    private var days: [(day: Date, entries: [PodcastPlayHistoryEntry])] {
        Dictionary(grouping: player.podcastPlayHistory) { Calendar.current.startOfDay(for: $0.playedAt) }
            .sorted { $0.key > $1.key }
            .map { (day: $0.key, entries: $0.value) }
    }

    var body: some View {
        if player.podcastPlayHistory.isEmpty {
            ContentUnavailableView {
                Label("还没有听过的播客", systemImage: "play.circle")
            } description: {
                Text("听过的单集会记在这里，点一下接着听。")
            }
        } else {
            List {
                ForEach(days, id: \.day) { day in
                    Section(TrackHistoryList.dayTitle(day.day)) {
                        ForEach(day.entries) { entry in
                            row(for: entry)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                player.removeFromHistory(day.entries[index])
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func row(for entry: PodcastPlayHistoryEntry) -> some View {
        let isCurrent = player.currentItem?.subscriptionID == entry.subscriptionID
            && player.currentItem?.episodeID == entry.episode.id

        return Button {
            // Playing the current episode again would pause it.
            if !(isCurrent && player.isPlaying) {
                player.playFromHistory(entry)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: entry.episode.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isCurrent ? AppTheme.podcastPrimary : AppTheme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Text(verbatim: entry.podcastName)
                        .foregroundStyle(AppTheme.textSecondary)
                    if entry.completed {
                        Text("· 听完了")
                            .foregroundStyle(AppTheme.textSecondary)
                    } else if let position = entry.resumePosition {
                        Text("· 听到 \(AudioPlayerManager.formatTime(position))")
                            .foregroundStyle(AppTheme.podcastPrimary)
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
