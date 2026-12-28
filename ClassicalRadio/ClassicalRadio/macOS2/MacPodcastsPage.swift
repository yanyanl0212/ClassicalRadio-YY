#if os(macOS)
import SwiftUI

/// The podcasts beside the episodes of the one chosen. Choosing another changes the episodes in place.
struct MacPodcastsPage: View {
    /// False in a narrow window: the podcasts keep only their covers.
    let showsNames: Bool

    @EnvironmentObject private var store: SubscriptionStore

    /// The podcast seen last, also after the app was closed.
    @AppStorage("mac_shown_podcast") private var shownID = ""

    private var podcasts: [Subscription] {
        store.podcastSubscriptions + StationCatalog.testPodcasts.map(\.station)
    }

    var body: some View {
        if podcasts.isEmpty {
            MacSubscriptionList(type: .podcast) { _ in }
        } else {
            let shown = podcasts.first { $0.id.uuidString == shownID }

            HStack(spacing: 0) {
                MacSubscriptionList(type: .podcast, layout: showsNames ? .names : .covers, selectedID: shown?.id) {
                    shownID = $0.id.uuidString
                }
                .frame(width: showsNames ? MacMetrics.podcastNamesWidth : MacMetrics.podcastCoversWidth)

                Divider()

                if let shown {
                    MacEpisodeList(podcast: shown)
                        // Another podcast starts over: its own episodes, fetched again.
                        .id(shown.id)
                } else {
                    ContentUnavailableView("选一个播客看它的单集", systemImage: SourceType.podcast.systemImage)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}
#endif
