import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var selectedTab: SourceType = .radio
    @State private var activeAddType: SourceType?
    @State private var showingFavorites = false
    @State private var showingPodcastQueue = false
    @State private var showingSleepTimer = false

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack {
                #if os(iOS)
                VStack(spacing: 0) {
                    iosHomeHeaderBar

                    Group {
                        switch selectedTab {
                        case .radio:
                            radioContent
                        case .podcast:
                            podcastContent
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Subscription.self) { subscription in
                    PodcastEpisodesView(subscription: subscription)
                }
                #else
                Group {
                    switch selectedTab {
                    case .radio:
                        radioContent
                    case .podcast:
                        podcastContent
                    }
                }
                .navigationTitle("")
                .navigationDestination(for: Subscription.self) { subscription in
                    PodcastEpisodesView(subscription: subscription)
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        SourceTabSwitcher(selection: $selectedTab)
                    }

                    ToolbarItemGroup(placement: .automatic) {
                        moreMenuButton
                        addToolbarButton
                    }
                }
                #endif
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
        .sheet(isPresented: $showingPodcastQueue) {
            PodcastQueueAndHistoryView()
        }
    }

    #if os(iOS)
    private var iosHomeHeaderBar: some View {
        VStack(spacing: 0) {
            ZStack {
                SourceTabSwitcher(selection: $selectedTab)

                HStack(spacing: 0) {
                    Spacer()

                    HStack(spacing: 8) {
                        moreMenuButton
                        addToolbarButton
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            Rectangle()
                .fill(AppTheme.borderSubtle.opacity(0.65))
                .frame(height: 0.5)
        }
        .background(AppTheme.surfaceBackground.ignoresSafeArea(edges: .top))
    }
    #endif

    private var moreMenuButton: some View {
        let sleepLabel = player.sleepRemainingText.map { "睡眠定时（剩余 \($0)）" } ?? "睡眠定时"
        let sleepIcon = player.isSleepTimerActive ? "alarm.fill" : "alarm"

        return Menu {
            if selectedTab == .radio {
                Button {
                    showingFavorites = true
                } label: {
                    let countText = favorites.tracks.isEmpty ? "" : "（\(favorites.tracks.count)）"
                    Label("收藏的曲目\(countText)", systemImage: favorites.tracks.isEmpty ? "heart.text.square" : "heart.text.square.fill")
                }
            } else {
                Button {
                    showingPodcastQueue = true
                } label: {
                    Label("待播与历史", systemImage: "list.bullet.rectangle.portrait")
                }
            }

            Button {
                showingSleepTimer = true
            } label: {
                Label(sleepLabel, systemImage: sleepIcon)
            }
        } label: {
            #if os(iOS)
            Image(systemName: "ellipsis")
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(Color.white)
                )
                .overlay(
                    Circle()
                        .stroke(AppTheme.borderSubtle, lineWidth: 1)
                )
                .contentShape(Circle())
            #else
            Image(systemName: "ellipsis.circle")
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
            #endif
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        #endif
        .tint(AppTheme.utilitySlate)
        .help("更多")
        .accessibilityLabel("更多")
        .popover(isPresented: $showingSleepTimer, arrowEdge: .top) {
            SleepTimerPopoverContent(isPresented: $showingSleepTimer)
                #if os(iOS)
                .presentationCompactAdaptation(.popover)
                #endif
        }
    }

    private var addToolbarButton: some View {
        let tint = AppTheme.primary(for: selectedTab)
        let label = selectedTab == .radio ? "添加电台" : "添加播客"
        return Button {
            activeAddType = selectedTab
        } label: {
            #if os(iOS)
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(tint)
                )
                .contentShape(Circle())
            #else
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
            #endif
        }
        .buttonStyle(.plain)
        .tint(tint)
        .help(label)
        .accessibilityLabel(label)
    }

    private var radioContent: some View {
        Group {
            let items = store.radioSubscriptions
            if items.isEmpty {
                ContentUnavailableView {
                    Label("还没有电台订阅", systemImage: SourceType.radio.systemImage)
                } description: {
                    Text("点击右上角 + 按钮添加 24 小时古典音乐直播电台。")
                }
            } else {
                List {
                    ForEach(items) { subscription in
                        let isCurrent = player.currentItem?.subscriptionID == subscription.id
                        Button {
                            player.playLive(subscription: subscription)
                        } label: {
                            SubscriptionRow(
                                subscription: subscription,
                                isCurrent: isCurrent,
                                isPlaying: player.isPlaying
                            )
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(isCurrent ? AppTheme.radioRowHighlight : nil)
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
                }
                #if os(iOS)
                .listStyle(.insetGrouped)
                #else
                .listStyle(.inset)
                #endif
            }
        }
    }

    private var podcastContent: some View {
        Group {
            let items = store.podcastSubscriptions
            if items.isEmpty {
                ContentUnavailableView {
                    Label("还没有播客订阅", systemImage: SourceType.podcast.systemImage)
                } description: {
                    Text("点击右上角 + 按钮添加古典音乐播客 RSS 链接。")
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
                #if os(iOS)
                .listStyle(.insetGrouped)
                #else
                .listStyle(.inset)
                #endif
            }
        }
    }
}

/// 居中电台 / 播客胶囊切换器（仅在首页显示，进入播客单集列表后自动隐藏并由返回按钮替代）
private struct SourceTabSwitcher: View {
    @Binding var selection: SourceType

    var body: some View {
        #if os(iOS)
        HStack(spacing: 2) {
            ForEach(SourceType.allCases) { source in
                let isSelected = selection == source
                let activeColor = AppTheme.primary(for: source)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selection = source
                    }
                } label: {
                    Text(source.tabTitle)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : AppTheme.utilitySlate)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? activeColor : Color.clear)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(source.tabTitle)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(width: 114, height: 32)
        .background(
            Capsule(style: .continuous)
                .fill(AppTheme.utilitySoftBackground)
        )
        #else
        HStack(spacing: 2) {
            ForEach(SourceType.allCases) { source in
                let isSelected = selection == source
                let activeColor = AppTheme.primary(for: source)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selection = source
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: source.systemImage)
                            .font(.system(size: 12, weight: .semibold))
                        Text(source.tabTitle)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? .white : AppTheme.utilitySlate)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isSelected ? activeColor : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(source.tabTitle)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            Capsule(style: .continuous)
                .fill(AppTheme.utilitySoftBackground)
        )
        #endif
    }
}

/// 电台与播客共用的睡眠定时闹钟按钮（支持拨动/滑动自由调节 1~120 分钟，统一使用深海蓝灰 #2B3A55）
struct SleepTimerMenuButton: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @State private var isHovering = false
    @State private var showingPicker = false

    var body: some View {
        let isActive = player.isSleepTimerActive
        Button {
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
            SleepTimerPopoverContent(isPresented: $showingPicker)
                #if os(iOS)
                .presentationCompactAdaptation(.popover)
                #endif
        }
    }
}

/// 睡眠定时拨动/滑动调节浮层（供首页 `⋯` 菜单与内页闹钟按钮共用）
struct SleepTimerPopoverContent: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @Binding var isPresented: Bool
    @State private var draftMinutes: Int = 30

    private let quickPresets = [15, 30, 45, 60]

    var body: some View {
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

            #if os(iOS)
            Picker("定时分钟", selection: $draftMinutes) {
                ForEach(1...120, id: \.self) { minute in
                    Text("\(minute) 分钟").tag(minute)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 128)
            .clipped()
            #else
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(draftMinutes)")
                        .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(AppTheme.utilitySlate)
                    Text("分钟后暂停")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Slider(
                    value: Binding(
                        get: { Double(draftMinutes) },
                        set: { draftMinutes = Int($0.rounded()) }
                    ),
                    in: 1...120,
                    step: 1
                )
                .tint(AppTheme.utilitySlate)

                HStack {
                    Text("1 分钟")
                    Spacer()
                    Stepper("", value: $draftMinutes, in: 1...120, step: 1)
                        .labelsHidden()
                    Spacer()
                    Text("120 分钟")
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
            }
            #endif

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
                        isPresented = false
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
                    isPresented = false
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
        .onAppear {
            if player.isSleepTimerActive && player.activeSleepMinutes > 0 {
                draftMinutes = player.activeSleepMinutes
            } else if draftMinutes <= 0 {
                draftMinutes = 30
            }
        }
    }
}

private struct SubscriptionRow: View {
    let subscription: Subscription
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

                Text(verbatim: subscription.hostDisplay)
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
