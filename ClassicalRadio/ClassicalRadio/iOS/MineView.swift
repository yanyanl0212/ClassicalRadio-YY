import SwiftUI

/// 「我的」页里的一行，点开是它自己的页面。要加新功能，在这里加一项，并放进 `MineGroup` 的某一组。
enum MineSection: Identifiable {
    case tracks
    case episodes
    case history
    case podcastHistory
    case downloads
    case recordings
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .tracks:
            return "收藏曲目"
        case .episodes:
            return "收藏单集"
        case .history:
            return "听过的曲目"
        case .podcastHistory:
            return "听过的播客"
        case .downloads:
            return "缓存播客"
        case .recordings:
            return "电台录音"
        case .about:
            return "关于和反馈"
        }
    }

    var systemImage: String {
        switch self {
        case .tracks:
            return "music.note.list"
        case .episodes:
            return "heart"
        case .history:
            return "clock.arrow.circlepath"
        case .podcastHistory:
            return "play.circle"
        case .downloads:
            return "arrow.down.circle"
        case .recordings:
            return "waveform"
        case .about:
            return "info.circle"
        }
    }

    @MainActor @ViewBuilder
    var page: some View {
        Group {
            switch self {
            case .tracks:
                FavoriteTracksList()
            case .episodes:
                FavoriteEpisodesList()
            case .history:
                TrackHistoryList(stationID: nil)
            case .podcastHistory:
                PodcastHistoryList()
            case .downloads:
                DownloadedEpisodesList()
            case .recordings:
                RecordingsList()
            case .about:
                AboutView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 「我的」页的分组：自己留下的、自动记下的、占手机空间的
enum MineGroup: CaseIterable, Identifiable {
    case saved
    case heard
    case stored

    var id: Self { self }

    var title: String {
        switch self {
        case .saved:
            return "收藏"
        case .heard:
            return "听过"
        case .stored:
            return "存在手机上"
        }
    }

    var sections: [MineSection] {
        switch self {
        case .saved:
            return [.tracks, .episodes]
        case .heard:
            return [.history, .podcastHistory]
        case .stored:
            return [.downloads, .recordings]
        }
    }
}

struct MineView: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favoriteTracks = FavoriteTrackStore.shared
    @ObservedObject private var history = TrackHistoryStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared
    @ObservedObject private var downloads = PodcastDownloadStore.shared
    @ObservedObject private var recorder = RadioRecorder.shared

    var body: some View {
        List {
            ForEach(MineGroup.allCases) { group in
                Section(header(for: group)) {
                    ForEach(group.sections) { section in
                        NavigationLink(value: section) {
                            row(for: section)
                        }
                    }
                }
            }

            Section {
                NavigationLink(value: MineSection.about) {
                    row(for: .about)
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
    }

    private func row(for section: MineSection) -> some View {
        HStack(spacing: 12) {
            Image(systemName: section.systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.utilitySoftBackground))

            Text(section.title)
                .font(.body.weight(.medium))
                .foregroundStyle(AppTheme.textPrimary)

            Spacer()

            Text(detail(for: section))
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .padding(.vertical, 4)
    }

    private func header(for group: MineGroup) -> String {
        let storedBytes = downloads.totalBytes + recorder.totalBytes
        guard group == .stored, storedBytes > 0 else { return group.title }
        return "\(group.title) · 共 \(PodcastDownloadStore.sizeText(storedBytes))"
    }

    private func detail(for section: MineSection) -> String {
        switch section {
        case .tracks:
            return favoriteTracks.tracks.isEmpty ? "" : "\(favoriteTracks.tracks.count) 首"
        case .episodes:
            return favoriteEpisodes.episodes.isEmpty ? "" : "\(favoriteEpisodes.episodes.count) 集"
        case .history:
            return history.entries.isEmpty ? "" : "\(history.entries.count) 首"
        case .podcastHistory:
            return player.podcastPlayHistory.isEmpty ? "" : "\(player.podcastPlayHistory.count) 集"
        case .downloads:
            if !downloads.downloading.isEmpty {
                return "正在下载 \(downloads.downloading.count) 集"
            }
            return downloads.episodes.isEmpty
                ? "" : "\(downloads.episodes.count) 集 · \(PodcastDownloadStore.sizeText(downloads.totalBytes))"
        case .recordings:
            return recorder.recordings.isEmpty
                ? "" : "\(recorder.recordings.count) 段 · \(PodcastDownloadStore.sizeText(recorder.totalBytes))"
        case .about:
            return ""
        }
    }
}
