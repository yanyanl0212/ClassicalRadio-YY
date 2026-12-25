import SwiftUI

/// 「我的」页里的一行，点开是它自己的页面。要加新功能，在这里加一项。
enum MineSection: CaseIterable, Identifiable {
    case tracks
    case history
    case episodes
    case downloads
    case recordings

    var id: Self { self }

    var title: String {
        switch self {
        case .tracks:
            return "收藏曲目"
        case .history:
            return "听过的曲目"
        case .episodes:
            return "收藏单集"
        case .downloads:
            return "缓存播客"
        case .recordings:
            return "电台录音"
        }
    }

    var systemImage: String {
        switch self {
        case .tracks:
            return "music.note.list"
        case .history:
            return "clock.arrow.circlepath"
        case .episodes:
            return "heart"
        case .downloads:
            return "arrow.down.circle"
        case .recordings:
            return "waveform"
        }
    }

    @MainActor @ViewBuilder
    var page: some View {
        Group {
            switch self {
            case .tracks:
                FavoriteTracksList()
            case .history:
                TrackHistoryList(stationID: nil)
            case .episodes:
                FavoriteEpisodesList()
            case .downloads:
                DownloadedEpisodesList()
            case .recordings:
                RecordingsList()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MineView: View {
    @ObservedObject private var favoriteTracks = FavoriteTrackStore.shared
    @ObservedObject private var history = TrackHistoryStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared
    @ObservedObject private var downloads = PodcastDownloadStore.shared
    @ObservedObject private var recorder = RadioRecorder.shared

    var body: some View {
        List(MineSection.allCases) { section in
            NavigationLink(value: section) {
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
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
    }

    private func detail(for section: MineSection) -> String {
        switch section {
        case .tracks:
            return favoriteTracks.tracks.isEmpty ? "" : "\(favoriteTracks.tracks.count) 首"
        case .history:
            return history.entries.isEmpty ? "" : "\(history.entries.count) 首"
        case .episodes:
            return favoriteEpisodes.episodes.isEmpty ? "" : "\(favoriteEpisodes.episodes.count) 集"
        case .downloads:
            if !downloads.downloading.isEmpty {
                return "正在下载 \(downloads.downloading.count) 集"
            }
            return downloads.episodes.isEmpty
                ? "" : "\(downloads.episodes.count) 集 · \(PodcastDownloadStore.sizeText(downloads.totalBytes))"
        case .recordings:
            return recorder.recordings.isEmpty
                ? "" : "\(recorder.recordings.count) 段 · \(PodcastDownloadStore.sizeText(recorder.totalBytes))"
        }
    }
}
