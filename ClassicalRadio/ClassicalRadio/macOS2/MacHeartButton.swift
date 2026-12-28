#if os(macOS)
import SwiftUI

struct MacHeartButton: View {
    let isSaved: Bool
    /// Says what a click does, for the tooltip and VoiceOver.
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The heart of what is playing: the track of a station, or the episode. A recording has none.
struct MacNowPlayingHeart: View {
    let item: PlaybackItem

    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var tracks = FavoriteTrackStore.shared
    @ObservedObject private var episodes = FavoriteEpisodeStore.shared

    var body: some View {
        if case .episode(let subscriptionID, let podcastName, let episode) = item {
            let isSaved = episodes.isFavorited(subscriptionID: subscriptionID, episodeID: episode.id)
            MacHeartButton(isSaved: isSaved, label: isSaved ? "取消收藏单集" : "收藏单集") {
                episodes.toggleFavorite(subscriptionID: subscriptionID, podcastName: podcastName, episode: episode)
            }
        } else if let track = player.shownTrackTitle {
            let isSaved = tracks.isFavorited(rawTitle: track, stationName: item.title)
            MacHeartButton(isSaved: isSaved, label: isSaved ? "取消收藏当前曲目" : "收藏当前曲目") {
                tracks.toggleFavorite(rawTitle: track, stationName: item.title)
            }
        }
    }
}
#endif
