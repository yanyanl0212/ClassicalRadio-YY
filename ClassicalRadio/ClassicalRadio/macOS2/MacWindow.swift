#if os(macOS)
import SwiftUI

/// The window: a sidebar, the page it selects, and the player bar along the bottom.
struct MacWindow: View {
    /// Not the default name, so the window does not open at the size remembered for the other Mac UI.
    static let sceneID = "mac2"
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var page = MacPage.stations
    @State private var addType: SourceType?
    @State private var pendingDeletion: Subscription?
    /// Nil once the user closed it. Not remembered: the next launch shows it again.
    @State private var panel: MacPanel? = .nowPlaying
    @State private var backupRequest: MacBackupRequest?
    @State private var loadedFeeds = MacLoadedFeeds()

    /// The panel is about what plays, and goes away with it.
    private var shownPanel: MacPanel? {
        player.currentItem == nil ? nil : panel
    }

    var body: some View {
        GeometryReader { window in
            let showsSidebarNames = window.size.width >= MacMetrics.sidebarNamesMinWindowWidth
            let sidebarWidth = MacMetrics.sidebarIconsWidth

            VStack(spacing: 0) {
                NavigationSplitView {
                    MacSidebar(page: $page, showsNames: showsSidebarNames)
                        .navigationSplitViewColumnWidth(
                            min: showsSidebarNames ? 180 : sidebarWidth,
                            ideal: showsSidebarNames ? 200 : sidebarWidth,
                            max: showsSidebarNames ? 260 : sidebarWidth
                        )
                } detail: {
                    HStack(spacing: 0) {
                        pageView(showsPodcastNames: window.size.width >= MacMetrics.podcastNamesMinWindowWidth)
                            .frame(maxWidth: .infinity)
                        // A column of its own: the system's inspector steps out of a narrow window.
                        if shownPanel != nil {
                            Divider()
                            panelView
                                .frame(width: MacMetrics.panelWidth(windowWidth: window.size.width))
                        }
                    }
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
                }

                Divider()
                MacPlayerBar(isCompact: window.size.width < MacMetrics.roomyBarMinWindowWidth, panel: $panel)
            }
        }
        // The title bar adds 52 to the height: the window stops at 640 by 440.
        .frame(minWidth: 640, minHeight: 388)
        .environment(\.macAskToDelete) { pendingDeletion = $0 }
        .focusedSceneValue(\.macWindow, MacWindowActions(page: $page, panel: $panel, backup: $backupRequest) { addType = $0 })
        // Esc is not a key of the menu item: there it would close the panel behind an open popover.
        // With no panel the key is left to the system.
        .onExitCommand(perform: shownPanel == nil ? nil : { panel = nil })
        .macBackup($backupRequest)
        // What the user starts shows itself, unless the panel is open on something that goes on.
        // An episode that follows by itself changes nothing.
        .onChange(of: player.currentItem) { old, new in
            guard let new, new != player.itemStartedByItself else { return }
            if old == nil || panel == nil || (panel == .captions && !player.captionsAreOn) {
                panel = .nowPlaying
            }
        }
        // Captions go on behind the list. Anywhere else nothing would show that they still run.
        .onChange(of: panel) { _, new in
            if new != .captions && new != .list && player.captionsAreOn {
                player.toggleCaptions()
            }
        }
        .onDisappear {
            if player.captionsAreOn {
                player.toggleCaptions()
            }
        }
        // Captions end with the station or episode they belong to, and their panel with them.
        .onChange(of: player.captionsAreOn) { _, isOn in
            if !isOn && panel == .captions {
                panel = .nowPlaying
            }
        }
        .sheet(item: $addType) { type in
            AddSubscriptionView(initialType: type) { name, urlString, type, language in
                store.add(name: name, urlString: urlString, type: type, language: language)
                page = MacPage(type)
            }
        }
        .confirmsDeletion(of: $pendingDeletion) { subscription in
            store.delete(subscription)
        }
    }

    @ViewBuilder
    private var panelView: some View {
        if let shownPanel, let item = player.currentItem {
            MacPanelView(panel: shownPanel, item: item) {
                panel = nil
            }
        }
    }

    @ViewBuilder
    private func pageView(showsPodcastNames: Bool) -> some View {
        switch page {
        case .stations:
            MacSubscriptionList(type: .radio, onSelect: player.playLive(subscription:))
        case .podcasts:
            MacPodcastsPage(showsNames: showsPodcastNames, loaded: loadedFeeds)
        case .favoriteTracks:
            MacFavoriteTracksPage()
        case .favoriteEpisodes:
            MacFavoriteEpisodesPage()
        case .trackHistory:
            MacTrackHistoryList(stationID: nil)
        case .podcastHistory:
            MacPodcastHistoryPage()
        case .recordings:
            MacRecordingsPage()
        }
    }
}
#endif
