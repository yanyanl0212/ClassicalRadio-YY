#if os(macOS)
import SwiftUI

/// A place the sidebar leads to. To add one, add a case, put it in a group and give it a view in `MacWindow`.
enum MacPage: Hashable {
    case stations
    case podcasts
    case favoriteTracks
    case favoriteEpisodes
    case trackHistory
    case podcastHistory
    case recordings

    static let library: [MacPage] = [.stations, .podcasts]
    static let mine: [MacPage] = [.favoriteTracks, .favoriteEpisodes, .trackHistory, .podcastHistory, .recordings]

    var title: String {
        switch self {
        case .stations: SourceType.radio.tabTitle
        case .podcasts: SourceType.podcast.tabTitle
        case .favoriteTracks: "收藏曲目"
        case .favoriteEpisodes: "收藏单集"
        case .trackHistory: "听过的曲目"
        case .podcastHistory: "听过的播客"
        case .recordings: "电台录音"
        }
    }

    var systemImage: String {
        switch self {
        case .stations: SourceType.radio.systemImage
        case .podcasts: SourceType.podcast.systemImage
        case .favoriteTracks: "music.note.list"
        case .favoriteEpisodes: "heart"
        case .trackHistory: "clock.arrow.circlepath"
        case .podcastHistory: "play.circle"
        case .recordings: "waveform"
        }
    }

    /// The kind of subscription this page lists. Nil when it lists none.
    var sourceType: SourceType? {
        switch self {
        case .stations: .radio
        case .podcasts: .podcast
        default: nil
        }
    }

    init(_ sourceType: SourceType) {
        self = sourceType == .radio ? .stations : .podcasts
    }
}

extension EnvironmentValues {
    /// Asks before it deletes a station or podcast. The window sets it, so there is one question for every way to delete.
    var macAskToDelete: (Subscription) -> Void {
        get { self[MacAskToDeleteKey.self] }
        set { self[MacAskToDeleteKey.self] = newValue }
    }
}

private struct MacAskToDeleteKey: EnvironmentKey {
    static let defaultValue: (Subscription) -> Void = { _ in }
}
#endif
