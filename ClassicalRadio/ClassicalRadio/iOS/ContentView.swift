import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared

    @State private var selectedTab: SourceType = .radio
    @State private var activeAddType: SourceType?
    @State private var showingFavorites = false
    @State private var showingFavoriteEpisodes = false
    @State private var showingPodcastQueue = false
    @State private var stationInfo: Subscription?

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                radioTab
                    .tabItem {
                        Label("电台", systemImage: SourceType.radio.systemImage)
                    }
                    .tag(SourceType.radio)

                podcastTab
                    .tabItem {
                        Label("播客", systemImage: SourceType.podcast.systemImage)
                    }
                    .tag(SourceType.podcast)
            }
            .tint(AppTheme.primary(for: selectedTab))

            MiniPlayerBar()
        }
        .sheet(item: $activeAddType) { sourceType in
            AddSubscriptionView(initialType: sourceType) { name, urlString, type in
                store.add(name: name, urlString: urlString, type: type)
                selectedTab = type
            }
        }
        .sheet(isPresented: $showingFavorites) {
            FavoritesView()
        }
        .sheet(isPresented: $showingFavoriteEpisodes) {
            FavoriteEpisodesView()
        }
        .sheet(isPresented: $showingPodcastQueue) {
            PodcastQueueAndHistoryView()
        }
        .sheet(item: $stationInfo) { station in
            StationInfoView(station: station)
        }
    }

    private var radioTab: some View {
        NavigationStack {
            Group {
                let items = store.radioSubscriptions
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("还没有电台订阅", systemImage: SourceType.radio.systemImage)
                    } description: {
                        Text("点击右上角 + 添加 24 小时古典音乐直播电台。")
                    }
                } else {
                    List {
                        ForEach(items) { subscription in
                            radioRow(for: subscription)
                            .contextMenu {
                                Button(role: .destructive) {
                                    store.delete(subscription)
                                } label: {
                                    Label("删除电台", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.delete(from: items, at: offsets)
                        }

                        if !StationCatalog.testStations.isEmpty {
                            Section("测试电台") {
                                ForEach(StationCatalog.testStations) { test in
                                    radioRow(for: test.station, detail: test.purpose)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("电台")
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    favoritesButton(count: favorites.tracks.count, label: "收藏曲目") {
                        showingFavorites = true
                    }
                }
                ToolbarItem(placement: .automatic) {
                    SleepTimerMenuButton()
                }
                ToolbarItem(placement: .automatic) {
                    addButton(title: "添加电台", type: .radio)
                }
            }
        }
    }

    private func radioRow(for subscription: Subscription, detail: String? = nil) -> some View {
        let isCurrent = player.currentItem?.subscriptionID == subscription.id

        return HStack(spacing: 4) {
            Button {
                player.playLive(subscription: subscription)
            } label: {
                SubscriptionRow(
                    subscription: subscription,
                    detail: detail,
                    isCurrent: isCurrent,
                    isPlaying: player.isPlaying
                )
            }
            .buttonStyle(.plain)

            Button {
                stationInfo = subscription
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("电台介绍：\(subscription.name)")
        }
        .listRowBackground(isCurrent ? AppTheme.radioRowHighlight : nil)
    }

    private var podcastTab: some View {
        NavigationStack {
            Group {
                let items = store.podcastSubscriptions
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("还没有播客订阅", systemImage: SourceType.podcast.systemImage)
                    } description: {
                        Text("点击右上角 + 添加古典音乐播客 RSS 链接。")
                    }
                } else {
                    List {
                        ForEach(items) { subscription in
                            let isCurrent = player.currentItem?.subscriptionID == subscription.id
                            NavigationLink(value: subscription) {
                                SubscriptionRow(
                                    subscription: subscription,
                                    isCurrent: isCurrent,
                                    isPlaying: player.isPlaying
                                )
                            }
                            .listRowBackground(isCurrent ? AppTheme.podcastRowHighlight : nil)
                            .contextMenu {
                                Button(role: .destructive) {
                                    store.delete(subscription)
                                } label: {
                                    Label("删除播客", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.delete(from: items, at: offsets)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("播客")
            .navigationDestination(for: Subscription.self) { subscription in
                PodcastEpisodesView(subscription: subscription)
            }
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    PodcastQueueToolbarButton {
                        showingPodcastQueue = true
                    }
                }
                ToolbarItem(placement: .automatic) {
                    favoritesButton(count: favoriteEpisodes.episodes.count, label: "收藏的单集") {
                        showingFavoriteEpisodes = true
                    }
                }
                ToolbarItem(placement: .automatic) {
                    SleepTimerMenuButton()
                }
                ToolbarItem(placement: .automatic) {
                    addButton(title: "添加播客", type: .podcast)
                }
            }
        }
        .tint(AppTheme.podcastPrimary)
    }

    private func favoritesButton(count: Int, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: count == 0 ? "heart.text.square" : "heart.text.square.fill")
                    .symbolRenderingMode(.monochrome)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption.weight(.medium))
                }
            }
            .foregroundStyle(AppTheme.utilitySlate)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .tint(AppTheme.utilitySlate)
        .accessibilityLabel(label)
    }

    private func addButton(title: String, type: SourceType) -> some View {
        Button {
            activeAddType = type
        } label: {
            Image(systemName: "plus")
                .fontWeight(.semibold)
                .foregroundStyle(AppTheme.primary(for: type))
        }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// 电台与播客共用的睡眠定时菜单按钮（统一使用深海蓝灰 #2B3A55，强制覆盖父容器 tint，确保电台与播客完全一致）
struct SleepTimerMenuButton: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @State private var isHovering = false

    var body: some View {
        Menu {
            ForEach(SleepTimerOption.allCases) { option in
                Button {
                    player.setSleepTimer(option)
                } label: {
                    HStack {
                        Text(option.label)
                        if player.activeSleepTimer == option {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            let isActive = player.activeSleepTimer != .off
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(AppTheme.utilitySlate)
                if let remaining = player.sleepRemainingText {
                    Text(remaining)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                }
            }
            .padding(.horizontal, isActive ? 7 : 5)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(
                    isActive
                        ? AppTheme.utilityActiveBackground
                        : (isHovering ? AppTheme.utilitySoftBackground : Color.clear)
                )
            )
        }
        .foregroundStyle(AppTheme.utilitySlate)
        .tint(AppTheme.utilitySlate)
        .onHover { isHovering = $0 }
        .help(player.sleepRemainingText.map { "睡眠定时剩余 \($0)" } ?? "睡眠定时")
        .accessibilityLabel("睡眠定时")
    }
}

private struct SubscriptionRow: View {
    let subscription: Subscription
    var detail: String?
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(iconBackground)
                    .frame(width: 42, height: 42)

                Image(systemName: subscription.type.systemImage)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(iconColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                // 使用系统字体，保证中文 + 空格 + ASCII 连字符 '-' 的间距与基线整齐统一
                Text(verbatim: subscription.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isCurrent ? iconColor : AppTheme.textPrimary)
                    .lineLimit(1)

                Text(verbatim: detail ?? subscription.hostDisplay)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isCurrent && subscription.type == .radio {
                Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .font(.subheadline)
                    .foregroundStyle(iconColor)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var iconBackground: Color {
        isCurrent
            ? AppTheme.iconTileActive(for: subscription.type)
            : AppTheme.iconTileIdle(for: subscription.type)
    }

    private var iconColor: Color {
        AppTheme.primary(for: subscription.type)
    }
}
