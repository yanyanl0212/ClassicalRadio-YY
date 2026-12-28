#if os(macOS)
import SwiftUI

/// Where to go: the library, the user's own lists with how many each holds, and what was heard last.
struct MacSidebar: View {
    @Binding var page: MacPage

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favoriteTracks = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared
    @ObservedObject private var trackHistory = TrackHistoryStore.shared
    @ObservedObject private var recorder = RadioRecorder.shared

    var body: some View {
        // A click on empty space would otherwise leave no page selected.
        List(selection: Binding<MacPage?>(get: { page }, set: { page = $0 ?? page })) {
            Section("资料库") {
                ForEach(MacPage.library, id: \.self, content: row)
            }
            Section("我的") {
                ForEach(MacPage.mine, id: \.self, content: row)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MacLastListenedCard()
        }
    }

    private func row(for page: MacPage) -> some View {
        Label(page.title, systemImage: page.systemImage)
            .badge(count(of: page))
    }

    private func count(of page: MacPage) -> Int {
        switch page {
        case .stations: store.radioSubscriptions.count
        case .podcasts: store.podcastSubscriptions.count
        case .favoriteTracks: favoriteTracks.tracks.count
        case .favoriteEpisodes: favoriteEpisodes.episodes.count
        case .trackHistory: trackHistory.entries.count
        case .podcastHistory: player.podcastPlayHistory.count
        case .recordings: recorder.recordings.count
        }
    }
}
#endif
