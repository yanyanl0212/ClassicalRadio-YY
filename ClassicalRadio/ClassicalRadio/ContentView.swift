import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var selectedTab: SourceType = .radio
    @State private var activeAddType: SourceType?
    @State private var showingFavorites = false
    @State private var showingPodcastQueue = false

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack {
                Group {
                    switch selectedTab {
                    case .radio:
                        radioContent
                    case .podcast:
                        podcastContent
                    }
                }
                .navigationTitle("")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .navigationDestination(for: Subscription.self) { subscription in
                    PodcastEpisodesView(subscription: subscription)
                }
                .toolbar {
                    #if os(iOS)
                    ToolbarItem(placement: .topBarLeading) {
                        SourceTabSwitcher(selection: $selectedTab)
                    }
                    #else
                    ToolbarItem(placement: .navigation) {
                        SourceTabSwitcher(selection: $selectedTab)
                    }
                    #endif

                    ToolbarItemGroup(placement: .automatic) {
                        if selectedTab == .radio {
                            Button {
                                showingFavorites = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: favorites.tracks.isEmpty ? "heart.text.square" : "heart.text.square.fill")
                                        .symbolRenderingMode(.monochrome)
                                        .foregroundStyle(AppTheme.utilitySlate)
                                    Text(favorites.tracks.isEmpty ? "收藏曲目" : "收藏曲目 (\(favorites.tracks.count))")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(AppTheme.utilitySlate)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                            .tint(AppTheme.utilitySlate)
                            .help("查看收藏曲目列表")
                            .accessibilityLabel("收藏曲目")
                        } else {
                            PodcastQueueToolbarButton {
                                showingPodcastQueue = true
                            }
                        }

                        AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                            .frame(width: 26, height: 26)

                        SleepTimerMenuButton()
                    }
                }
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

    private var radioContent: some View {
        ZStack(alignment: .bottomTrailing) {
            let items = store.radioSubscriptions
            if items.isEmpty {
                ContentUnavailableView {
                    Label("还没有电台订阅", systemImage: SourceType.radio.systemImage)
                } description: {
                    Text("点击右下角按钮添加 24 小时古典音乐直播电台。")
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
                .contentMargins(.bottom, 84, for: .scrollContent)
            }

            floatingAddButton(
                title: "添加电台",
                systemImage: SourceType.radio.systemImage,
                tint: AppTheme.radioPrimary
            ) {
                activeAddType = .radio
            }
            .padding(.trailing, 18)
            .padding(.bottom, 16)
        }
    }

    private var podcastContent: some View {
        ZStack(alignment: .bottomTrailing) {
            let items = store.podcastSubscriptions
            if items.isEmpty {
                ContentUnavailableView {
                    Label("还没有播客订阅", systemImage: SourceType.podcast.systemImage)
                } description: {
                    Text("点击右下角按钮添加古典音乐播客 RSS 链接。")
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
                .contentMargins(.bottom, 84, for: .scrollContent)
            }

            floatingAddButton(
                title: "添加播客",
                systemImage: SourceType.podcast.systemImage,
                tint: AppTheme.podcastPrimary
            ) {
                activeAddType = .podcast
            }
            .padding(.trailing, 18)
            .padding(.bottom, 16)
        }
    }

    private func floatingAddButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 24, height: 24)

                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .black))
                        .padding(2.5)
                        .background(Circle().fill(Color.white))
                        .foregroundStyle(tint)
                        .offset(x: 6, y: -5)
                }

                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .foregroundStyle(.white)
            .background(
                Capsule(style: .continuous)
                    .fill(tint)
                    .shadow(color: tint.opacity(0.32), radius: 8, x: 0, y: 4)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// 左上角电台 / 播客切换器（仅在首页显示，进入播客单集列表后自动隐藏并由返回按钮替代）
private struct SourceTabSwitcher: View {
    @Binding var selection: SourceType

    var body: some View {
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
                #if os(iOS)
                .presentationCompactAdaptation(.popover)
                #endif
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
