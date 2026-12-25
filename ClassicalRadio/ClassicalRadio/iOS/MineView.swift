import SwiftUI

/// 「我的」页。要加新内容，在 MineSection 里加一项。
struct MineView: View {
    private enum MineSection: CaseIterable, Identifiable {
        case tracks
        case episodes

        var id: Self { self }

        var title: String {
            switch self {
            case .tracks:
                return "收藏曲目"
            case .episodes:
                return "收藏单集"
            }
        }
    }

    @ObservedObject private var favoriteTracks = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared

    @State private var section: MineSection = .tracks

    var body: some View {
        VStack(spacing: 0) {
            Picker("我的", selection: $section) {
                ForEach(MineSection.allCases) { section in
                    Text(label(for: section)).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Group {
                switch section {
                case .tracks:
                    FavoriteTracksList()
                case .episodes:
                    FavoriteEpisodesList()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentMargins(.top, 8, for: .scrollContent)
        }
    }

    private func label(for section: MineSection) -> String {
        let count: Int
        switch section {
        case .tracks:
            count = favoriteTracks.tracks.count
        case .episodes:
            count = favoriteEpisodes.episodes.count
        }
        return count == 0 ? section.title : "\(section.title) \(count)"
    }
}
