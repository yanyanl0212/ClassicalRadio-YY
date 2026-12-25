import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared

    @Namespace private var tabSwitchNamespace

    @State private var selectedTab: SourceType = .radio
    @State private var podcastNavPath = NavigationPath()
    @State private var activeAddType: SourceType?
    @State private var showingFavorites = false
    @State private var showingFavoriteEpisodes = false
    @State private var showingPodcastQueue = false
    @State private var stationInfo: Subscription?
    @State private var isResumeDrawerExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack(path: $podcastNavPath) {
                VStack(spacing: 0) {
                    fixedHeaderBar

                    TabView(selection: $selectedTab) {
                        radioPage
                            .tag(SourceType.radio)

                        podcastPage
                            .tag(SourceType.podcast)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(.spring(response: 0.34, dampingFraction: 0.86), value: selectedTab)
                }
                .onChange(of: selectedTab) { _, _ in
                    isResumeDrawerExpanded = false
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Subscription.self) { subscription in
                    PodcastEpisodesView(subscription: subscription)
                }
            }
            .tint(AppTheme.primary(for: selectedTab))

            MiniPlayerBar()
        }
        .sheet(item: $activeAddType) { sourceType in
            AddSubscriptionView(initialType: sourceType) { name, urlString, type in
                store.add(name: name, urlString: urlString, type: type)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    selectedTab = type
                }
            }
        }
        .sheet(isPresented: $showingFavorites) {
            FavoriteTracksView()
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

    // MARK: - 固定顶部栏（不随列表左右翻页滑动）

    private var fixedHeaderBar: some View {
        HStack(spacing: 12) {
            topTabSwitcher

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                headerFavoritesButton

                SleepTimerMenuButton()

                addButton(
                    title: selectedTab == .radio ? "添加电台" : "添加播客",
                    type: selectedTab
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(AppTheme.surfaceBackground))
            .overlay(Capsule().stroke(AppTheme.borderSubtle, lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var topTabSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(SourceType.allCases) { type in
                let isSelected = selectedTab == type
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        selectedTab = type
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: type.systemImage)
                            .font(.system(size: 12, weight: .semibold))
                        Text(type == .radio ? "电台" : "播客")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(isSelected ? AppTheme.primary(for: type) : AppTheme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(AppTheme.iconTileIdle(for: type))
                                .matchedGeometryEffect(id: "tabIndicator", in: tabSwitchNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(AppTheme.surfaceBackground))
        .overlay(Capsule().stroke(AppTheme.borderSubtle, lineWidth: 1))
        .fixedSize()
    }

    private var headerFavoritesButton: some View {
        let isRadio = selectedTab == .radio
        let count = isRadio ? favorites.tracks.count : favoriteEpisodes.episodes.count
        let symbolName: String = isRadio
            ? "music.note.list"
            : (count == 0 ? "bookmark" : "bookmark.fill")

        return Button {
            if isRadio {
                showingFavorites = true
            } else {
                showingFavoriteEpisodes = true
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbolName)
                    .symbolRenderingMode(.monochrome)
                    .contentTransition(.symbolEffect(.replace))
                if count > 0 {
                    Text("\(count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(AppTheme.utilitySlate)
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .animation(.easeInOut(duration: 0.25), value: selectedTab)
            .animation(.easeInOut(duration: 0.2), value: count)
        }
        .buttonStyle(.plain)
        .tint(AppTheme.utilitySlate)
        .accessibilityLabel(isRadio ? "收藏曲目" : "收藏的单集")
    }

    private func addButton(title: String, type: SourceType) -> some View {
        Button {
            activeAddType = type
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.primary(for: type))
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .animation(.easeInOut(duration: 0.25), value: type)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    // MARK: - 电台页

    private var radioPage: some View {
        ZStack(alignment: .bottom) {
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

                        if !StationCatalog.testStations.isEmpty {
                            Section("测试电台") {
                                ForEach(StationCatalog.testStations) { test in
                                    radioRow(for: test.station, detail: test.purpose)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .contentMargins(.top, 8, for: .scrollContent)
                }
            }

            if player.currentItem?.isLive != true, let lastRadio = player.lastPlayedRadio {
                radioResumeDrawer(station: lastRadio)
                    .padding(.bottom, 12)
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

    private func radioResumeDrawer(station: Subscription) -> some View {
        HStack {
            Spacer()
            HStack(spacing: 0) {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        isResumeDrawerExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isResumeDrawerExpanded ? "chevron.right" : "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(AppTheme.utilitySlate)
                        if !isResumeDrawerExpanded {
                            Image(systemName: SourceType.radio.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.radioPrimary)
                        }
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, isResumeDrawerExpanded ? 6 : 12)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isResumeDrawerExpanded ? "收起" : "展开上次电台")

                if isResumeDrawerExpanded {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isResumeDrawerExpanded = false
                        }
                        player.resumeLastRadio()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(AppTheme.radioPrimary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(AppTheme.iconTileIdle(for: .radio)))

                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: station.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Text("回到直播")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .frame(maxWidth: 165, alignment: .leading)
                        }
                        .padding(.trailing, 14)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 22,
                    bottomLeadingRadius: 22,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .fill(AppTheme.surfaceBackground)
                .shadow(color: Color.black.opacity(0.08), radius: 8, y: 2)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 22,
                    bottomLeadingRadius: 22,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .stroke(AppTheme.borderSubtle, lineWidth: 1)
            )
        }
    }

    // MARK: - 播客页

    private var podcastPage: some View {
        ZStack(alignment: .bottom) {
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
                    }
                    .listStyle(.insetGrouped)
                    .contentMargins(.top, 8, for: .scrollContent)
                }
            }

            if player.currentItem?.isLive != false, let lastEntry = player.lastPlayedPodcastEntry {
                podcastResumeDrawer(entry: lastEntry)
                    .padding(.bottom, 12)
            }
        }
    }

    private func podcastResumeDrawer(entry: PodcastPlayHistoryEntry) -> some View {
        HStack {
            Spacer()
            HStack(spacing: 0) {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        isResumeDrawerExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isResumeDrawerExpanded ? "chevron.right" : "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(AppTheme.utilitySlate)
                        if !isResumeDrawerExpanded {
                            Image(systemName: SourceType.podcast.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.podcastPrimary)
                        }
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, isResumeDrawerExpanded ? 6 : 12)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isResumeDrawerExpanded ? "收起" : "展开上次播客")

                if isResumeDrawerExpanded {
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isResumeDrawerExpanded = false
                            }
                            player.resumePodcast(from: entry)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(AppTheme.podcastPrimary)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(AppTheme.podcastSoftBackground))

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: entry.episode.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                        .lineLimit(1)

                                    let positionText: String = {
                                        if entry.completed {
                                            return "已听完"
                                        }
                                        if let sec = entry.lastPositionSeconds, sec > 1 {
                                            return "停在 \(AudioPlayerManager.formatTime(sec))"
                                        }
                                        return "点击继续"
                                    }()
                                    Text(positionText)
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: 155, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            showingPodcastQueue = true
                        } label: {
                            Image(systemName: "list.number")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.utilitySlate)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(AppTheme.utilitySoftBackground))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("播放列表与历史")
                    }
                    .padding(.trailing, 10)
                    .padding(.vertical, 6)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 22,
                    bottomLeadingRadius: 22,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .fill(AppTheme.surfaceBackground)
                .shadow(color: Color.black.opacity(0.08), radius: 8, y: 2)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 22,
                    bottomLeadingRadius: 22,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .stroke(AppTheme.borderSubtle, lineWidth: 1)
            )
        }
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
