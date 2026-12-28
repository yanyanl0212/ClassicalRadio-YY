#if os(macOS)
import SwiftUI

/// The podcasts beside the episodes of the one chosen. Choosing another changes the episodes in place.
struct MacPodcastsPage: View {
    /// False in a narrow window: the podcasts keep only their covers.
    let showsNames: Bool
    let loaded: MacLoadedFeeds

    @EnvironmentObject private var store: SubscriptionStore

    /// The podcast seen last, also after the app was closed.
    @AppStorage("mac_shown_podcast") private var shownID = ""

    private var podcasts: [Subscription] {
        store.podcastSubscriptions + StationCatalog.testPodcasts.map(\.station)
    }

    var body: some View {
        // With none chosen, or the chosen one deleted, the first one shows.
        if let shown = podcasts.first(where: { $0.id.uuidString == shownID }) ?? podcasts.first {
            HStack(spacing: 0) {
                MacSubscriptionList(type: .podcast, layout: showsNames ? .names : .covers, selectedID: shown.id) {
                    shownID = $0.id.uuidString
                }
                .frame(width: showsNames ? MacMetrics.podcastNamesWidth : MacMetrics.podcastCoversWidth)

                Divider()

                MacEpisodeList(podcast: shown, loaded: loaded)
                    // Another podcast starts over, with its own episodes.
                    .id(shown.id)
            }
        } else {
            MacSubscriptionList(type: .podcast) { _ in }
        }
    }
}
#endif
