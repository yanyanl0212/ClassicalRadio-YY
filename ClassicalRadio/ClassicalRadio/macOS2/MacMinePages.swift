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
                ForEach(favorites.episodes, content: row)
            }
        }
    }

    private func row(for favorite: FavoriteEpisode) -> some View {
        let isCurrent = player.currentItem?.isEpisode(favorite.episode.id, of: favorite.subscriptionID) == true

        return MacListRow(
            cover: MacDay.cover(of: favorite.episode, podcastName: favorite.podcastName, podcastID: favorite.subscriptionID),
            title: favorite.episode.title,
            tint: isCurrent ? AppTheme.podcastPrimary : nil,
            details: [.detail(favorite.episode.durationText), .detail(favorite.podcastName)].compactMap { $0 },
            status: .detail(MacDay.date(favorite.savedAt)),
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

        return MacListRow(
            cover: MacDay.cover(of: entry.episode, podcastName: entry.podcastName, podcastID: entry.subscriptionID),
            title: entry.episode.title,
            tint: isCurrent ? AppTheme.podcastPrimary : nil,
            details: [
                entry.completed
                    ? .detail("听完了")
                    : .detail(position.map { "听到 \(AudioPlayerManager.formatTime($0))" }, tint: AppTheme.podcastPrimary),
                .detail(entry.podcastName),
            ].compactMap { $0 },
            status: .detail(MacDay.time(entry.playedAt)),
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

/// The pieces of stations the listener recorded. A click plays one.
struct MacRecordingsPage: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var recorder = RadioRecorder.shared

    @State private var pendingDeletion: Recording?

    var body: some View {
        if recorder.recordings.isEmpty {
            ContentUnavailableView {
                Label("还没有录音", systemImage: "waveform")
            } description: {
                Text("听电台时点播放栏的「录音」，再点一下就保存在这里。")
            }
        } else {
            List {
                Section {
                    ForEach(recorder.recordings, content: row)
                } footer: {
                    Text("共 \(PodcastDownloadStore.sizeText(recorder.totalBytes))。录音不会自动删除，右键可以删掉。")
                }
            }
            .alert(
                "删除「\(pendingDeletion?.title ?? "")」？",
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { recording in
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    player.deleteRecording(recording)
                }
            } message: { _ in
                Text("录下的声音会一起删掉，找不回来。")
            }
        }
    }

    @ViewBuilder
    private func row(for recording: Recording) -> some View {
        let isCurrent = player.currentItem?.isPlaying(recording) == true
        let cover = Cover(name: recording.stationName)

        // The title already says the station and when.
        if let duration = recording.duration {
            MacListRow(
                cover: cover,
                title: recording.title,
                tint: isCurrent ? AppTheme.radioPrimary : nil,
                details: [
                    .detail(AudioPlayerManager.formatTime(duration)),
                    .detail(recorder.sizeText(for: recording)),
                ].compactMap { $0 },
                action: {
                    // Playing the current recording again would pause it.
                    if !(isCurrent && player.isPlaying) {
                        player.playRecording(recording)
                    }
                }
            ) { _ in
            }
            .contextMenu {
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([recorder.fileURL(for: recording)])
                }
                Button("删除") {
                    pendingDeletion = recording
                }
            }
        } else {
            // Still being written: it can neither be played nor deleted yet.
            MacListRow(
                cover: cover,
                title: recording.title,
                status: .detail(recorder.startedAt == recording.startedAt ? "正在录" : "正在保存", tint: AppTheme.liveBadge)
            ) { _ in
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

    /// The year only where it is not this one.
    static func dateWithYear(_ date: Date) -> String {
        Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
            ? self.date(date)
            : date.formatted(.dateTime.year().month().day())
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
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
