#if os(macOS)
import SwiftUI

/// The window: a sidebar, the page it selects, and the player bar along the bottom.
struct MacWindow: View {
    /// Not the default name, so the window does not open at the size remembered for the other Mac UI.
    static let sceneID = "mac2"
    /// Below this the sidebar steps aside. The button in the toolbar brings it back over the page.
    private static let sidebarMinWindowWidth: CGFloat = 760
    /// Below this the player bar has no room for the words on its buttons.
    private static let roomyBarMinWindowWidth: CGFloat = 860

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var page = MacPage.stations
    @State private var openPodcasts: [Subscription] = []
    @State private var sidebar = NavigationSplitViewVisibility.all
    @State private var addType: SourceType?
    @State private var pendingDeletion: Subscription?

    var body: some View {
        GeometryReader { window in
            VStack(spacing: 0) {
                NavigationSplitView(columnVisibility: $sidebar) {
                    MacSidebar(page: $page)
                        .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
                } detail: {
                    NavigationStack(path: $openPodcasts) {
                        pageView
                            .navigationTitle(page.title)
                            .toolbar {
                                if let type = page.sourceType {
                                    ToolbarItem(placement: .primaryAction) {
                                        Button {
                                            addType = type
                                        } label: {
                                            Label("添加", systemImage: "plus")
                                                .labelStyle(.titleAndIcon)
                                        }
                                        .help("添加\(type.tabTitle)")
                                    }
                                }
                            }
                            .navigationDestination(for: Subscription.self) { podcast in
                                MacEpisodeList(podcast: podcast)
                            }
                    }
                }

                Divider()
                MacPlayerBar(isCompact: window.size.width < Self.roomyBarMinWindowWidth)
            }
            .onChange(of: window.size.width < Self.sidebarMinWindowWidth, initial: true) { _, isNarrow in
                sidebar = isNarrow ? .detailOnly : .all
            }
        }
        // The title bar adds 52 to the height: the window stops at 640 by 440.
        .frame(minWidth: 640, minHeight: 388)
        .environment(\.macAskToDelete) { pendingDeletion = $0 }
        .onChange(of: page) { _, _ in
            openPodcasts = []
        }
        .sheet(item: $addType) { type in
            AddSubscriptionView(initialType: type) { name, urlString, type, language in
                store.add(name: name, urlString: urlString, type: type, language: language)
                page = MacPage(type)
            }
        }
        .confirmsDeletion(of: $pendingDeletion) { subscription in
            store.delete(subscription)
            openPodcasts.removeAll { $0.id == subscription.id }
        }
    }

    @ViewBuilder
    private var pageView: some View {
        switch page {
        case .stations:
            MacSubscriptionList(type: .radio, onSelect: player.playLive(subscription:))
        case .podcasts:
            MacSubscriptionList(type: .podcast) { openPodcasts = [$0] }
        case .favoriteTracks:
            MacFavoriteTracksPage()
        case .favoriteEpisodes:
            MacFavoriteEpisodesPage()
        case .trackHistory:
            MacTrackHistoryList(stationID: nil)
        case .podcastHistory:
            MacPodcastHistoryPage()
        }
    }
}
#endif
