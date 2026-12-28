#if os(macOS)
import SwiftUI

/// The window: a sidebar, the page it selects, and the player bar along the bottom.
struct MacWindow: View {
    /// Not the default name, so the window does not open at the size remembered for the other Mac UI.
    static let sceneID = "mac2"
    /// Below this the sidebar steps aside. The button in the toolbar brings it back over the page.
    private static let sidebarMinWindowWidth: CGFloat = 760
    /// Below this the player bar has no room for the words on its buttons.
    private static let roomyBarMinWindowWidth: CGFloat = 960
    /// Below this the panel has no room beside the page, and lies over it.
    private static let panelBesideMinWindowWidth: CGFloat = 900

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var page = MacPage.stations
    @State private var openPodcasts: [Subscription] = []
    @State private var sidebar = NavigationSplitViewVisibility.all
    @State private var addType: SourceType?
    @State private var pendingDeletion: Subscription?
    /// Nil once the user closed it. Not remembered: the next launch shows it again.
    @State private var panel: MacPanel? = .nowPlaying
    @State private var backupRequest: MacBackupRequest?

    /// The panel is about what plays, and goes away with it.
    private var shownPanel: MacPanel? {
        player.currentItem == nil ? nil : panel
    }

    var body: some View {
        GeometryReader { window in
            let isPanelBeside = window.size.width >= Self.panelBesideMinWindowWidth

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
                .inspector(isPresented: Binding(
                    get: { isPanelBeside && shownPanel != nil },
                    // The system writes false when a narrowing window pushes the column out.
                    // That must not close the panel: it then lies over the page.
                    set: { _ in }
                )) {
                    panelView
                        .inspectorColumnWidth(min: 280, ideal: 330, max: 480)
                }
                .overlay(alignment: .trailing) {
                    if !isPanelBeside && shownPanel != nil {
                        panelOverPage
                    }
                }

                Divider()
                MacPlayerBar(isCompact: window.size.width < Self.roomyBarMinWindowWidth, panel: $panel)
            }
            .onChange(of: window.size.width < Self.sidebarMinWindowWidth, initial: true) { _, isNarrow in
                sidebar = isNarrow ? .detailOnly : .all
            }
        }
        // The title bar adds 52 to the height: the window stops at 640 by 440.
        .frame(minWidth: 640, minHeight: 388)
        .environment(\.macAskToDelete) { pendingDeletion = $0 }
        .focusedSceneValue(\.macWindow, MacWindowActions(page: $page, panel: $panel, backup: $backupRequest) { addType = $0 })
        // Esc is not a key of the menu item: there it would close the panel behind an open popover.
        // With no panel the key is left to the system.
        .onExitCommand(perform: shownPanel == nil ? nil : { panel = nil })
        .onChange(of: page) { _, _ in
            openPodcasts = []
        }
        .usesSavedCaptionLanguage()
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
            openPodcasts.removeAll { $0.id == subscription.id }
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

    /// A click on the page beside the panel closes it.
    private var panelOverPage: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { panel = nil }
            Divider()
            panelView
                .frame(width: 320)
                .background(.regularMaterial)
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
        case .recordings:
            MacRecordingsPage()
        }
    }
}
#endif
