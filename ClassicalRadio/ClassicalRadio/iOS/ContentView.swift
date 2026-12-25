import SwiftUI

/// 首页顶部的几页。它和 SourceType（订阅的类型）分开，因为「我的」不是一种订阅。
enum HomePage: CaseIterable, Identifiable {
    case radio
    case podcast
    case mine

    var id: Self { self }

    var title: String {
        switch self {
        case .radio, .podcast:
            return sourceType?.tabTitle ?? ""
        case .mine:
            return "我的"
        }
    }

    /// The kind of subscription this page lists. Nil when it lists none.
    var sourceType: SourceType? {
        switch self {
        case .radio:
            return .radio
        case .podcast:
            return .podcast
        case .mine:
            return nil
        }
    }

    var tint: Color {
        sourceType.map(AppTheme.primary(for:)) ?? AppTheme.utilitySlate
    }

    var selectedBackground: Color {
        sourceType.map(AppTheme.iconTileIdle(for:)) ?? AppTheme.utilitySoftBackground
    }

    init(_ sourceType: SourceType) {
        switch sourceType {
        case .radio:
            self = .radio
        case .podcast:
            self = .podcast
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    @Namespace private var tabSwitchNamespace

    @State private var selectedPage: HomePage = .radio
    @State private var navigationPath = NavigationPath()
    @State private var activeAddType: SourceType?
    @State private var showingPodcastQueue = false
    @State private var stationInfo: Subscription?
    @State private var pendingDeletion: Subscription?
    @State private var isResumeDrawerExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack(path: $navigationPath) {
                VStack(spacing: 0) {
                    fixedHeaderBar

                    TabView(selection: $selectedPage) {
                        radioPage
                            .tag(HomePage.radio)

                        podcastPage
                            .tag(HomePage.podcast)

                        MineView()
                            .tag(HomePage.mine)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(.spring(response: 0.34, dampingFraction: 0.86), value: selectedPage)
                }
                .onChange(of: selectedPage) { _, _ in
                    isResumeDrawerExpanded = false
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Subscription.self) { subscription in
                    PodcastEpisodesView(subscription: subscription)
                }
                .navigationDestination(for: MineSection.self) { section in
                    section.page
                }
            }
            .tint(selectedPage.tint)

            MiniPlayerBar {
                selectedPage = .mine
                navigationPath = NavigationPath([MineSection.tracks])
            }
        }
        .sheet(item: $activeAddType) { sourceType in
            AddSubscriptionView(initialType: sourceType) { name, urlString, type, language in
                store.add(name: name, urlString: urlString, type: type, language: language)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    selectedPage = HomePage(type)
                }
            }
        }
        .confirmsDeletion(of: $pendingDeletion, onDelete: store.delete)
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
                SleepTimerMenuButton()

                if let type = selectedPage.sourceType {
                    addButton(title: "添加\(type.tabTitle)", type: type)
                }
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
            ForEach(HomePage.allCases) { page in
                let isSelected = selectedPage == page
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        selectedPage = page
                    }
                } label: {
                    Text(page.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? page.tint : AppTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(page.selectedBackground)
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
                                        pendingDeletion = subscription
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

            if player.currentItem?.isLive != true,
               let lastRadio = player.lastPlayedRadio.flatMap({ store.subscription(id: $0.id) }) {
                radioResumeDrawer(station: lastRadio)
                    .padding(.bottom, 12)
            }
        }
    }

    private func radioRow(for subscription: Subscription, detail: String? = nil) -> some View {
        let isCurrent = player.currentItem?.isLive == true && player.currentItem?.subscriptionID == subscription.id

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

            if detail == nil {
                starButton(for: subscription)
            }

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

    private func starButton(for subscription: Subscription) -> some View {
        let isStarred = subscription.starredAt != nil

        return Button {
            withAnimation {
                store.toggleStar(subscription)
            }
        } label: {
            Image(systemName: isStarred ? "star.fill" : "star")
                .font(.system(size: 17))
                .foregroundStyle(isStarred ? AppTheme.starYellow : AppTheme.textSecondary)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        // Inside a NavigationLink, this keeps the tap from opening the row.
        .buttonStyle(.borderless)
        .accessibilityLabel(isStarred ? "取消星标：\(subscription.name)" : "加星标：\(subscription.name)")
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
                                HStack(spacing: 4) {
                                    SubscriptionRow(
                                        subscription: subscription,
                                        isCurrent: isCurrent,
                                        isPlaying: player.isPlaying
                                    )
                                    starButton(for: subscription)
                                }
                            }
                            .listRowBackground(isCurrent ? AppTheme.podcastRowHighlight : nil)
                            .contextMenu {
                                Button(role: .destructive) {
                                    pendingDeletion = subscription
                                } label: {
                                    Label("删除播客", systemImage: "trash")
                                }
                            }
                        }

                        if !StationCatalog.testPodcasts.isEmpty {
                            Section("测试播客") {
                                ForEach(StationCatalog.testPodcasts) { test in
                                    let isCurrent = player.currentItem?.subscriptionID == test.id
                                    NavigationLink(value: test.station) {
                                        SubscriptionRow(
                                            subscription: test.station,
                                            detail: test.purpose,
                                            isCurrent: isCurrent,
                                            isPlaying: player.isPlaying
                                        )
                                    }
                                    .listRowBackground(isCurrent ? AppTheme.podcastRowHighlight : nil)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .contentMargins(.top, 8, for: .scrollContent)
                }
            }

            if player.currentItem?.episodeID == nil, let lastEntry = player.lastPlayedPodcastEntry {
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
                                        if let sec = entry.resumePosition {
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

/// 电台与播客共用的睡眠定时闹钟按钮（支持拨动/滑动自由调节 1~120 分钟，统一使用深海蓝灰 #2B3A55）
struct SleepTimerMenuButton: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @State private var isHovering = false
    @State private var showingPicker = false
    @State private var draftMinutes: Int = 30

    private let quickPresets = [15, 30, 45, 60]

    var body: some View {
        let isActive = player.isSleepTimerActive
        Button {
            if isActive && player.activeSleepMinutes > 0 {
                draftMinutes = player.activeSleepMinutes
            } else if draftMinutes <= 0 {
                draftMinutes = 30
            }
            showingPicker.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isActive ? "alarm.fill" : "alarm")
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
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppTheme.utilitySlate)
        .tint(AppTheme.utilitySlate)
        .onHover { isHovering = $0 }
        .help(player.sleepRemainingText.map { "定时关闭剩余 \($0)" } ?? "定时关闭")
        .accessibilityLabel("定时关闭")
        .popover(isPresented: $showingPicker, arrowEdge: .top) {
            sleepTimerPopoverContent
                .presentationCompactAdaptation(.popover)
        }
    }

    private var sleepTimerPopoverContent: some View {
        VStack(spacing: 12) {
            HStack {
                Label("定时关闭", systemImage: "alarm")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                if let remaining = player.sleepRemainingText {
                    Text("剩余 \(remaining)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                }
            }

            Picker("定时分钟", selection: $draftMinutes) {
                ForEach(1...120, id: \.self) { minute in
                    Text("\(minute) 分钟").tag(minute)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 128)
            .clipped()

            // 快捷预设
            HStack(spacing: 6) {
                ForEach(quickPresets, id: \.self) { preset in
                    let isSelected = draftMinutes == preset
                    Button {
                        draftMinutes = preset
                    } label: {
                        Text("\(preset)分")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isSelected ? .white : AppTheme.utilitySlate)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(isSelected ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                if player.isSleepTimerActive {
                    Button {
                        player.setSleepTimerMinutes(0)
                        showingPicker = false
                    } label: {
                        Text("关闭定时")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(AppTheme.utilitySoftBackground))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    player.setSleepTimerMinutes(draftMinutes)
                    showingPicker = false
                } label: {
                    Text(player.isSleepTimerActive ? "更新定时" : "开始定时")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(AppTheme.utilitySlate))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 264)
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
