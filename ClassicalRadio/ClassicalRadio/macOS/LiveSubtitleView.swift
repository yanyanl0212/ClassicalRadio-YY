import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct LiveSubtitleView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    private enum LiveHistoryTab: String, CaseIterable, Identifiable {
        case subtitles
        case tracks

        var id: String { rawValue }
    }

    private static let podcastSpeedOptions: [Float] = [0.5, 0.8, 1.0, 1.25, 1.5]

    @State private var copiedFeedback = false
    @State private var copiedTrackFeedback = false
    @State private var copiedHistoryListFeedback = false
    @State private var copiedTrackRowID: UUID?
    /// 独立管理「在 Apple Music 中打开」的加载状态，完全不与本地收藏夹状态联动
    @State private var openingAppleMusicKey: String?
    @State private var selectedLiveHistoryTab: LiveHistoryTab = .subtitles
    @State private var subtitleSortNewestFirst = true
    /// 播客单集介绍的独立展示状态（与实时字幕文本、字幕历史数组、滚动位置完全隔离）
    @State private var showEpisodeNotes = false
    @State private var activeEpisodeNotes: EpisodeNotesPayload?
    /// 播客字幕窗口内的独立进度条拖拽状态
    @State private var isDraggingPodcastSlider = false
    @State private var podcastSliderValue: Double = 0
    @State private var showingFavoritesSheet = false
    @State private var showingPodcastQueueSheet = false
    @State private var isHoveringCloseButton = false
    @State private var isUserScrolling = false
    @State private var resumeScrollWorkItem: DispatchWorkItem?

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            macSheetHeader
            Divider()
            sheetMainBody
        }
        .frame(minWidth: 520, minHeight: 680)
        .onChange(of: player.currentItem) { _, newItem in
            handleItemChanged(newItem)
        }
        .onAppear {
            activeEpisodeNotes = player.currentItem.flatMap { EpisodeNotesPayload.from(playbackItem: $0) }
        }
        .sheet(isPresented: $showingFavoritesSheet) {
            FavoritesView()
        }
        .sheet(isPresented: $showingPodcastQueueSheet) {
            PodcastQueueAndHistoryView()
        }
        #else
        NavigationStack {
            sheetMainBody
                .navigationTitle(player.currentItem?.isLive == true ? "实时字幕与曲目" : "播客字幕")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                }
                .onChange(of: player.currentItem) { _, newItem in
                    handleItemChanged(newItem)
                }
                .onAppear {
                    activeEpisodeNotes = player.currentItem.flatMap { EpisodeNotesPayload.from(playbackItem: $0) }
                }
                .sheet(isPresented: $showingFavoritesSheet) {
                    FavoritesView()
                }
                .sheet(isPresented: $showingPodcastQueueSheet) {
                    PodcastQueueAndHistoryView()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        #endif
    }

    /// 贴近 Apple 原生 Sheet 习惯的左上角关闭按钮（电台与播客窗口完全统一）
    private var nativeCloseButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(isHoveringCloseButton ? AppTheme.textPrimary : AppTheme.utilitySlate)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHoveringCloseButton = hovering
        }
        #if os(macOS)
        .keyboardShortcut(.cancelAction)
        #endif
        .help("关闭")
        .accessibilityLabel("关闭")
    }

    #if os(macOS)
    /// macOS 弹窗独立顶部栏：左上角采用 Apple 原生风格圆形关闭按钮，标题居中
    private var macSheetHeader: some View {
        HStack {
            nativeCloseButton

            Spacer()

            Text(player.currentItem?.isLive == true ? "实时字幕与曲目" : "播客字幕")
                .font(.headline)
                .lineLimit(1)

            Spacer()

            Color.clear
                .frame(width: 32, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
    #endif

    private var sheetMainBody: some View {
        VStack(spacing: 0) {
            if let item = player.currentItem {
                if !item.isLive {
                    podcastLyricsContent(for: item)
                } else {
                    liveRadioContent(for: item)
                }
            } else {
                ContentUnavailableView("当前没有正在播放的内容", systemImage: "captions.bubble")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(AppTheme.utilitySlate)
    }

    private func handleItemChanged(_ newItem: PlaybackItem?) {
        activeEpisodeNotes = newItem.flatMap { EpisodeNotesPayload.from(playbackItem: $0) }
        isDraggingPodcastSlider = false
        podcastSliderValue = 0
        if newItem?.isLive == true {
            showEpisodeNotes = false
        }
    }

    // MARK: - 播客字幕视图（进度条 + 多档倍速 + 官方字幕优先 + 独立单集介绍）

    private func podcastLyricsContent(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            // 顶部节目信息 + 音频投送 + 播放控制行（与播客主界面一致的向后 15s / 播放 / 向前 15s / 播放下一集）
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Text(verbatim: item.subtitle)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 8) {
                        AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                            .frame(width: 24, height: 24)

                        Button {
                            player.skip(by: -15)
                        } label: {
                            Image(systemName: "gobackward.15")
                                .font(.system(size: 17))
                                .foregroundStyle(AppTheme.utilitySlate)
                        }
                        .buttonStyle(.plain)
                        .help("向后 15s")
                        .accessibilityLabel("快退 15 秒")

                        Button {
                            player.togglePlayPause()
                        } label: {
                            if player.isBuffering && player.isPlaying {
                                ProgressView()
                                    .controlSize(.small)
                                    .frame(width: 28, height: 28)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 19))
                                    .foregroundStyle(AppTheme.utilitySlate)
                                    .frame(width: 28, height: 28)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

                        Button {
                            player.skip(by: 15)
                        } label: {
                            Image(systemName: "goforward.15")
                                .font(.system(size: 17))
                                .foregroundStyle(AppTheme.utilitySlate)
                        }
                        .buttonStyle(.plain)
                        .help("向前 15s")
                        .accessibilityLabel("快进 15 秒")

                        let nextEpisode = player.podcastQueue.first
                        Button {
                            _ = player.playNextInQueue()
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AppTheme.utilitySlate)
                                .opacity(nextEpisode == nil ? 0.35 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .disabled(nextEpisode == nil)
                        .help(nextEpisode.map { "播放下一集：\($0.episode.title)" } ?? "播放下一集（播放列表为空）")
                        .accessibilityLabel("播放下一集")
                    }
                }

                // 播客字幕窗口内可拖拽 / 点击跳转播放进度条
                VStack(spacing: 2) {
                    Slider(
                        value: Binding(
                            get: { isDraggingPodcastSlider ? podcastSliderValue : player.currentTime },
                            set: { newValue in
                                podcastSliderValue = newValue
                                isDraggingPodcastSlider = true
                            }
                        ),
                        in: 0...max(player.duration, 1),
                        onEditingChanged: { editing in
                            if editing {
                                isDraggingPodcastSlider = true
                            } else {
                                player.seek(to: podcastSliderValue)
                                isDraggingPodcastSlider = false
                            }
                        }
                    )
                    .tint(AppTheme.utilitySlate)
                    .controlSize(.small)

                    HStack {
                        Text(AudioPlayerManager.formatTime(isDraggingPodcastSlider ? podcastSliderValue : player.currentTime))
                        Spacer()
                        Text(AudioPlayerManager.formatTime(player.duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 10)

            // 独立分段切换：「实时字幕」vs「单集介绍」（状态完全隔离，不清空或打断字幕）
            Picker("播客面板模式", selection: $showEpisodeNotes) {
                Text("实时字幕").tag(false)
                Text("单集介绍").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            Divider()

            // ZStack 保持字幕与历史列表常驻挂载，切换「单集介绍」时完全保留识别任务与历史滚动位置
            ZStack {
                VStack(spacing: 0) {
                    // 播客快捷控制条：精简倍速 / 锁定句 / 播放列表 /（官方字幕时）复制全文
                    listeningAssistBar
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)

                    Divider()

                    if player.isLoadingTranscript {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("正在加载官方时间轴字幕…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if player.hasTimedTranscript {
                        syncedPodcastLyricsList
                    } else {
                        noOfficialTranscriptFallback(for: item)
                    }
                }
                .opacity(showEpisodeNotes ? 0 : 1)
                .allowsHitTesting(!showEpisodeNotes)
                .accessibilityHidden(showEpisodeNotes)

                if showEpisodeNotes {
                    EpisodeNotesContentView(
                        payload: activeEpisodeNotes ?? EpisodeNotesPayload.from(playbackItem: item),
                        showCloseButton: true,
                        onClose: {
                            showEpisodeNotes = false
                        }
                    )
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var listeningAssistBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 精简多档倍速菜单：0.5x / 0.8x / 1x / 1.25x / 1.5x（无多余括号说明）
                let isCustomRate = abs(player.playbackRate - 1.0) > 0.01
                Menu {
                    ForEach(Self.podcastSpeedOptions, id: \.self) { rate in
                        Button {
                            player.setPlaybackRate(rate)
                        } label: {
                            HStack {
                                Text(formattedSpeed(rate))
                                if abs(player.playbackRate - rate) < 0.01 {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(formattedSpeed(player.playbackRate), systemImage: "gauge.with.needle")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(isCustomRate ? AppTheme.utilityActiveBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(AppTheme.utilitySlate)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("调节播放倍速")
                .accessibilityLabel("播放倍速")

                // 锁定当前句
                Button {
                    player.isSubtitleLocked.toggle()
                } label: {
                    Label(
                        player.isSubtitleLocked ? "已锁定" : "锁定句",
                        systemImage: player.isSubtitleLocked ? "lock.fill" : "lock.open"
                    )
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(player.isSubtitleLocked ? AppTheme.utilityActiveBackground : AppTheme.utilitySoftBackground)
                    )
                    .foregroundStyle(AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)

                // 播客播放列表与历史快捷入口（共通深海蓝灰 #2B3A55）
                Button {
                    showingPodcastQueueSheet = true
                } label: {
                    Label(
                        player.podcastQueue.isEmpty ? "播放列表" : "播放列表(\(player.podcastQueue.count))",
                        systemImage: "list.number"
                    )
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(player.podcastQueue.isEmpty ? AppTheme.utilitySoftBackground : AppTheme.utilityActiveBackground)
                    )
                    .foregroundStyle(AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
                .help("查看播客播放列表与播放历史")

                // 有官方时间轴字幕（不显示「停止转写」栏）时，在快捷条提供一键复制全文
                if player.hasTimedTranscript {
                    Button {
                        copyFullSubtitles(player.copyAllSubtitlesToClipboard())
                    } label: {
                        Label(
                            copiedFeedback ? "已复制" : "复制全文",
                            systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(copiedFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(copiedFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                    .disabled(player.subtitleHistoryItems.isEmpty && player.displayedCurrentLine.isEmpty)
                }
            }
        }
    }

    private func formattedSpeed(_ rate: Float) -> String {
        if abs(rate - 0.5) < 0.01 { return "0.5x" }
        if abs(rate - 0.8) < 0.01 { return "0.8x" }
        if abs(rate - 1.0) < 0.01 { return "1x" }
        if abs(rate - 1.25) < 0.01 { return "1.25x" }
        if abs(rate - 1.5) < 0.01 { return "1.5x" }
        return String(format: "%.2gx", rate)
    }

    private var syncedPodcastLyricsList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(player.transcriptCues.enumerated()), id: \.element.id) { index, cue in
                            let isActive = player.activeCueIndex == index

                            Button {
                                isUserScrolling = false
                                player.seek(to: cue.startTime)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(verbatim: cue.text)
                                        .font(isActive ? .title3.weight(.bold) : .body.weight(.medium))
                                        .foregroundStyle(isActive ? AppTheme.textPrimary : AppTheme.textSecondary.opacity(0.48))
                                        .lineSpacing(4)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)

                                    if isActive {
                                        Text(cue.formattedStartTime)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(AppTheme.utilitySlate)
                                    }
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(cue.id)
                            .animation(.easeInOut(duration: 0.25), value: isActive)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 44)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6).onChanged { _ in
                        if !isUserScrolling {
                            isUserScrolling = true
                        }
                        scheduleResumeHint()
                    }
                )
                .onChange(of: player.activeCueIndex) { _, newIndex in
                    guard !isUserScrolling,
                          !player.isSubtitleLocked,
                          let idx = newIndex,
                          idx < player.transcriptCues.count else { return }
                    let targetID = player.transcriptCues[idx].id
                    withAnimation(.easeInOut(duration: 0.45)) {
                        proxy.scrollTo(targetID, anchor: .center)
                    }
                }
                .onAppear {
                    if let idx = player.activeCueIndex, idx < player.transcriptCues.count {
                        proxy.scrollTo(player.transcriptCues[idx].id, anchor: .center)
                    }
                }

                if isUserScrolling {
                    Button {
                        isUserScrolling = false
                        if let idx = player.activeCueIndex, idx < player.transcriptCues.count {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                proxy.scrollTo(player.transcriptCues[idx].id, anchor: .center)
                            }
                        }
                    } label: {
                        Label("回到当前", systemImage: "arrow.down.to.line")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(AppTheme.utilitySlate))
                            .foregroundStyle(.white)
                            .shadow(radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 18)
                    .padding(.bottom, 18)
                    .transition(.opacity)
                }
            }
        }
    }

    private func noOfficialTranscriptFallback(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            // 识别状态健康徽标 + 语言选择 + 启停转写 + 复制全文（紧挨着停止转写按钮）
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        healthStatusBadge

                        Picker("语言", selection: $transcriber.selectedLanguage) {
                            ForEach(SpeechLanguage.allCases) { lang in
                                Text(lang.label).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .onChange(of: transcriber.selectedLanguage) { _, _ in
                            transcriber.restartIfActive(url: item.url, isLive: false)
                        }

                        Button {
                            transcriber.toggle(for: item.url, isLive: false)
                        } label: {
                            Text(transcriber.isActive ? "停止转写" : "启用实时转写")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(transcriber.isActive ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                                )
                                .foregroundStyle(transcriber.isActive ? Color.white : AppTheme.utilitySlate)
                        }
                        .buttonStyle(.plain)

                        // 「复制全文」移至「停止转写」按钮旁边
                        Button {
                            copyFullSubtitles(player.copyAllSubtitlesToClipboard())
                        } label: {
                            Label(
                                copiedFeedback ? "已复制" : "复制全文",
                                systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(copiedFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                            )
                            .foregroundStyle(copiedFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                        }
                        .buttonStyle(.plain)
                        .disabled(transcriber.history.isEmpty && player.displayedCurrentLine.isEmpty)
                    }
                }

                if let detail = transcriber.healthState.detailText {
                    HStack(spacing: 8) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if transcriber.needsSpeechSettingsAccess {
                            Button {
                                openSpeechPrivacySettings()
                            } label: {
                                Text("打开系统设置")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AppTheme.utilitySlate))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }

                        if transcriber.healthState.canRetry {
                            Button {
                                transcriber.retry()
                            } label: {
                                Text("重试")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
                                    .foregroundStyle(AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if !transcriber.isActive {
                    Text("该期播客暂无官方字幕。开启后将自动缓存并按当前播放时间同步转写，支持随时跳转和快进/快退 15 秒。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            // 主字幕展示卡片（当前句高亮 + 淡色上一句）
            let currentText = player.displayedCurrentLine
            let previousText = player.displayedPreviousLine
            if !currentText.isEmpty || !previousText.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !previousText.isEmpty {
                        Text(verbatim: previousText)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary.opacity(0.62))
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }

                    if !currentText.isEmpty {
                        Text(verbatim: currentText)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.2), value: currentText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(AppTheme.utilityCardSoftTint)

                Divider()
            }

            historyListView(items: transcriber.history, allowSeek: true)
        }
    }

    // MARK: - 电台直播字幕视图（曲目参考 + 独立 Apple Music 跳转 + 宽松口播字幕 + 独立分段历史）

    private func liveRadioContent(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            // 顶部电台标题 + 音频投送 + 播放控制
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 6, height: 6)
                        Text("LIVE")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(AppTheme.liveBadge))
                    .foregroundStyle(.white)

                    Text(verbatim: item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                        .frame(width: 24, height: 24)

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                }

                // 快捷操作栏：识别状态徽标 + 语言 + 启停口播字幕 + 锁定句
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        healthStatusBadge

                        Picker("语言", selection: $transcriber.selectedLanguage) {
                            ForEach(SpeechLanguage.allCases) { lang in
                                Text(lang.label).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .onChange(of: transcriber.selectedLanguage) { _, _ in
                            transcriber.restartIfActive(url: item.url, isLive: true)
                        }

                        Button {
                            transcriber.toggle(for: item.url, isLive: true)
                        } label: {
                            Text(transcriber.isActive ? "停止口播字幕" : "开启口播字幕")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(transcriber.isActive ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                                )
                                .foregroundStyle(transcriber.isActive ? Color.white : AppTheme.utilitySlate)
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.isSubtitleLocked.toggle()
                        } label: {
                            Label(
                                player.isSubtitleLocked ? "已锁定" : "锁定句",
                                systemImage: player.isSubtitleLocked ? "lock.fill" : "lock.open"
                            )
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(player.isSubtitleLocked ? AppTheme.utilityActiveBackground : AppTheme.utilitySoftBackground)
                            )
                            .foregroundStyle(AppTheme.utilitySlate)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 电台直播字幕同步延迟微调条（解决电台缓冲导致字幕比耳朵快的问题）
                if transcriber.isActive {
                    liveSyncDelayControlRow
                }

                if let detail = transcriber.healthState.detailText, transcriber.healthState != .silenceOrMusic {
                    HStack(spacing: 8) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if transcriber.needsSpeechSettingsAccess {
                            Button {
                                openSpeechPrivacySettings()
                            } label: {
                                Text("打开系统设置")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AppTheme.utilitySlate))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }

                        if transcriber.healthState.canRetry {
                            Button {
                                transcriber.retry()
                            } label: {
                                Text("重试")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
                                    .foregroundStyle(AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            // 固定顶部的轻量级「专有名词 / 曲目参考」提示栏 + 独立的本地收藏 & Apple Music 打开操作
            if let trackInfo = player.liveSubtitle, !trackInfo.isEmpty {
                let isSaved = favorites.isFavorited(rawTitle: trackInfo, stationName: item.title)
                let appleMusicKey = "current|\(item.title)|\(trackInfo)"
                let isOpeningAM = openingAppleMusicKey == appleMusicKey

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "music.note.list")
                            .font(.caption)
                            .foregroundStyle(AppTheme.utilitySlate)
                        Text("曲目参考")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.utilitySlate)
                        Spacer()
                        Text("涉及人名/外文曲名以曲目信息为准")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Text(verbatim: trackInfo)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .textSelection(.enabled)
                        .lineLimit(2)

                    // 收藏当前曲目 & 独立唤起 Apple Music（两者完全解耦，互不联动）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            // 1. 仅操作本地「收藏当前曲目」（未收藏深海蓝灰 #2B3A55，已收藏柔和心形红 #E05A5A）
                            Button {
                                favorites.toggleFavorite(rawTitle: trackInfo, stationName: item.title)
                            } label: {
                                Label(
                                    isSaved ? "已收藏当前曲目" : "收藏当前曲目",
                                    systemImage: isSaved ? "heart.fill" : "heart"
                                )
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(isSaved ? AppTheme.favoriteSoftBackground : AppTheme.utilitySoftBackground)
                                )
                                .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)
                            .help(isSaved ? "已收藏当前曲目到本地清单，点击取消" : "收藏当前曲目到本地清单")

                            // 2. 独立打开 Apple Music（统一深海蓝灰 #2B3A55，不常驻显示红色）
                            Button {
                                openInAppleMusicDecoupled(rawTitle: trackInfo, key: appleMusicKey)
                            } label: {
                                HStack(spacing: 4) {
                                    if isOpeningAM {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "arrow.up.right.square")
                                    }
                                    Text("在 Apple Music 中打开")
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                                .foregroundStyle(AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)
                            .disabled(isOpeningAM)
                            .help("直接匹配并打开 Apple Music（不影响本 App 内的收藏状态）")

                            // 3. 复制曲名
                            Button {
                                copyTrackInfo("\(trackInfo) — \(item.title)")
                            } label: {
                                Label(
                                    copiedTrackFeedback ? "已复制" : "复制曲名",
                                    systemImage: copiedTrackFeedback ? "checkmark" : "doc.on.doc"
                                )
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(copiedTrackFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                                )
                                .foregroundStyle(copiedTrackFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)

                            // 4. 查看收藏曲目列表（统一深海蓝灰 #2B3A55）
                            Button {
                                showingFavoritesSheet = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: favorites.tracks.isEmpty ? "heart.text.square" : "heart.text.square.fill")
                                        .foregroundStyle(AppTheme.utilitySlate)
                                    Text(favorites.tracks.isEmpty ? "收藏曲目" : "收藏曲目(\(favorites.tracks.count))")
                                        .foregroundStyle(AppTheme.utilitySlate)
                                }
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                            }
                            .buttonStyle(.plain)
                            .help("查看收藏曲目列表")
                        }
                    }

                    Text("「在 Apple Music 中打开」与本地「收藏当前曲目」相互独立，跳转后可在 Apple Music 手动收藏")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(AppTheme.utilityCardSoftTint)

                Divider()
            }

            // 宽松易读的口播实时字幕主卡片（与曲目参考分层展示，纯音乐时克制提示）
            liveSpeechDisplayCard
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

            Divider()

            // 独立分段的「字幕历史 / 曲目历史」区域，切换标签页不影响上方曲目参考与主字幕框
            liveHistorySection
        }
    }

    // MARK: - 电台独立分段历史区域（字幕历史 vs 曲目历史）

    private var liveHistorySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("历史记录分类", selection: $selectedLiveHistoryTab) {
                Text(transcriber.history.isEmpty ? "字幕历史" : "字幕历史 (\(transcriber.history.count))")
                    .tag(LiveHistoryTab.subtitles)
                Text(player.trackHistory.isEmpty ? "曲目历史" : "曲目历史 (\(player.trackHistory.count))")
                    .tag(LiveHistoryTab.tracks)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .onChange(of: selectedLiveHistoryTab) { _, _ in
                copiedHistoryListFeedback = false
            }

            if selectedLiveHistoryTab == .subtitles {
                liveSubtitleHistoryTabView
            } else {
                liveTrackHistoryTabView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(AppTheme.utilitySlate)
    }

    /// 独立标签页 1：字幕历史（仅展示语音识别口播字幕，支持倒序/正序切换与复制全文）
    private var liveSubtitleHistoryTabView: some View {
        let items = subtitleSortNewestFirst
            ? Array(transcriber.history.reversed())
            : transcriber.history

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(items.isEmpty ? "口播字幕记录" : "口播字幕 · 共 \(items.count) 条")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)

                Spacer()

                Button {
                    subtitleSortNewestFirst.toggle()
                } label: {
                    Label(subtitleSortNewestFirst ? "倒序" : "正序", systemImage: "arrow.up.arrow.down")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
                .help(subtitleSortNewestFirst ? "当前：最新在前，点击切换为按时间正序" : "当前：最早在前，点击切换为最新在前")

                Button {
                    copyHistoryListText(player.copySpeechSubtitlesToClipboard(newestFirst: subtitleSortNewestFirst))
                } label: {
                    Label(
                        copiedHistoryListFeedback ? "已复制" : "复制全文",
                        systemImage: copiedHistoryListFeedback ? "checkmark" : "doc.on.doc"
                    )
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(copiedHistoryListFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                    )
                    .foregroundStyle(copiedHistoryListFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
                .disabled(transcriber.history.isEmpty && transcriber.currentSentence.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            if items.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "captions.bubble")
                        .font(.title3)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("暂无字幕记录")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("开启上方「口播字幕」后，识别到的主持人发言将按时间保存在这里。")
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(items) { entry in
                    HStack(alignment: .top, spacing: 12) {
                        Text(entry.timestampLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                            .frame(minWidth: 54, alignment: .leading)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: entry.text)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .multilineTextAlignment(.leading)

                            Text(entry.sourceLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary.opacity(0.75))
                        }
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.plain)
            }
        }
    }

    /// 独立标签页 2：曲目历史（仅展示 ICY / timedMetadata 推送曲目，收藏与打开 Apple Music 完全解耦）
    private var liveTrackHistoryTabView: some View {
        let tracks = player.trackHistory

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(tracks.isEmpty ? "电台推送曲目记录" : "已播放曲目 · 共 \(tracks.count) 首")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)

                Spacer()

                if !tracks.isEmpty {
                    Button {
                        copyHistoryListText(player.copyTrackHistoryToClipboard())
                    } label: {
                        Label(
                            copiedHistoryListFeedback ? "已复制" : "复制列表",
                            systemImage: copiedHistoryListFeedback ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(copiedHistoryListFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(copiedHistoryListFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            if tracks.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "music.note.list")
                        .font(.title3)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("暂无曲目记录")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("电台推送新的正在播放曲目后，会自动记录时间戳与电台来源。")
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(tracks) { entry in
                    liveTrackHistoryRow(entry)
                        .padding(.vertical, 4)
                }
                .listStyle(.plain)
            }
        }
    }

    private func liveTrackHistoryRow(_ entry: TrackHistoryEntry) -> some View {
        let isSaved = favorites.isFavorited(rawTitle: entry.title, stationName: entry.stationName)
        let rowAMKey = "history|\(entry.id.uuidString)"
        let isOpeningAM = openingAppleMusicKey == rowAMKey
        let isCopied = copiedTrackRowID == entry.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(entry.formattedTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                HStack(spacing: 3) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 9))
                    Text(verbatim: entry.stationName)
                        .lineLimit(1)
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(AppTheme.neutralChipBackground))

                Spacer()
            }

            Text(verbatim: entry.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.textPrimary)
                .textSelection(.enabled)
                .multilineTextAlignment(.leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // 1. 仅操作本地曲目收藏（未收藏深海蓝灰 #2B3A55，已收藏柔和心形红 #E05A5A）
                    Button {
                        favorites.toggleFavorite(rawTitle: entry.title, stationName: entry.stationName)
                    } label: {
                        Label(
                            isSaved ? "已收藏曲目" : "收藏曲目",
                            systemImage: isSaved ? "heart.fill" : "heart"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(isSaved ? AppTheme.favoriteSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)

                    // 2. 独立在 Apple Music 打开（统一深海蓝灰 #2B3A55，不常驻显示红色）
                    Button {
                        openInAppleMusicDecoupled(rawTitle: entry.title, key: rowAMKey)
                    } label: {
                        HStack(spacing: 4) {
                            if isOpeningAM {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.up.right.square")
                            }
                            Text("在 Apple Music 打开")
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                    .disabled(isOpeningAM)

                    // 3. 复制曲名
                    Button {
                        copyTrackHistoryRow(entry)
                    } label: {
                        Label(
                            isCopied ? "已复制" : "复制曲名",
                            systemImage: isCopied ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(isCopied ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(isCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func openInAppleMusicDecoupled(rawTitle: String, key: String) {
        guard openingAppleMusicKey != key else { return }
        openingAppleMusicKey = key
        Task {
            let url = await favorites.resolveAppleMusicURLWithoutSaving(rawTitle: rawTitle)
            await MainActor.run {
                if openingAppleMusicKey == key {
                    openingAppleMusicKey = nil
                }
                if let url {
                    openURL(url)
                }
            }
        }
    }

    private var liveSpeechDisplayCard: some View {
        let activeSpeech = player.isSubtitleLocked ? player.displayedCurrentLine : transcriber.currentSentence
        let previousSpeech = player.isSubtitleLocked ? player.displayedPreviousLine : transcriber.previousSentence

        return VStack(alignment: .leading, spacing: 10) {
            if !transcriber.isActive {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.and.mic")
                        .foregroundStyle(.secondary)
                    Text("点击上方「开启口播字幕」，可在主持人发言时实时显示易读短句。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if transcriber.healthState == .silenceOrMusic && activeSpeech.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "music.quarternote.3")
                        .font(.title3)
                        .foregroundStyle(AppTheme.utilitySlate.opacity(0.85))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("音乐播放中 · 暂无口播")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("正在安静聆听，主持人开始讲话时会自动出现字幕。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.neutralChipBackground)
                )
            } else if !activeSpeech.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !previousSpeech.isEmpty && previousSpeech != activeSpeech {
                        Text(verbatim: previousSpeech)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary.opacity(0.62))
                            .lineSpacing(5)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }

                    Text(verbatim: activeSpeech)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineSpacing(7)
                        .textSelection(.enabled)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: activeSpeech)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.utilityCardSoftTint)
                )
            } else if transcriber.livePendingQueueCount > 0 {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已捕获口播，正在对齐播放延迟（\(transcriber.liveDelayText)）…")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("若觉得字幕偏快或偏慢，可用上方「-2s / +2s」实时微调同步。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.neutralChipBackground.opacity(0.55))
                )
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(transcriber.healthState.badgeTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var liveSyncDelayControlRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.2.circlepath")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("同步延迟：\(transcriber.liveDelayText)")
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                transcriber.adjustLiveDelay(by: -LiveStreamTranscriber.liveDelayStep)
            } label: {
                Text("-0.5s")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
            }
            .buttonStyle(.plain)
            .disabled(!transcriber.canDecreaseLiveDelay)
            .help("字幕偏慢时点此提前 0.5 秒")

            Button {
                transcriber.adjustLiveDelay(by: LiveStreamTranscriber.liveDelayStep)
            } label: {
                Text("+0.5s")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
            }
            .buttonStyle(.plain)
            .disabled(!transcriber.canIncreaseLiveDelay)
            .help("字幕抢跑偏快时点此延后 0.5 秒")

            Button {
                transcriber.autoCalibrateLiveDelay()
            } label: {
                Text("自动")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.utilityActiveBackground))
                    .foregroundStyle(AppTheme.utilitySlate)
            }
            .buttonStyle(.plain)
            .help("根据当前电台播放缓冲自动估算同步延迟")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppTheme.neutralChipBackground.opacity(0.45))
        )
    }

    // MARK: - 识别健康状态徽标

    private var healthStatusBadge: some View {
        HStack(spacing: 6) {
            switch transcriber.healthState {
            case .preparing:
                ProgressView()
                    .controlSize(.mini)
            case .listening:
                Circle()
                    .fill(AppTheme.statusPositive)
                    .frame(width: 8, height: 8)
            case .paused, .idle, .silenceOrMusic:
                Circle()
                    .fill(AppTheme.textSecondary.opacity(0.6))
                    .frame(width: 8, height: 8)
            case .stalled:
                Circle()
                    .fill(AppTheme.warningAmber)
                    .frame(width: 8, height: 8)
            case .interrupted:
                Circle()
                    .fill(AppTheme.destructive)
                    .frame(width: 8, height: 8)
            }

            Text(transcriber.healthState.badgeTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(badgeForegroundColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(badgeBackgroundColor))
    }

    private var badgeForegroundColor: Color {
        switch transcriber.healthState {
        case .listening: return AppTheme.statusPositive
        case .preparing: return AppTheme.utilitySlate
        case .stalled: return AppTheme.warningAmber
        case .interrupted: return AppTheme.destructive
        case .paused, .idle, .silenceOrMusic: return AppTheme.textSecondary
        }
    }

    private var badgeBackgroundColor: Color {
        switch transcriber.healthState {
        case .listening: return AppTheme.statusPositiveSoftBackground
        case .preparing: return AppTheme.utilitySoftBackground
        case .stalled: return AppTheme.warningSoftBackground
        case .interrupted: return AppTheme.destructiveSoftBackground
        case .paused, .idle, .silenceOrMusic: return AppTheme.neutralChipBackground
        }
    }

    // MARK: - 播客实时转写历史记录列表（支持点击任意一句跳转回听）

    private func historyListView(items: [SubtitleHistoryItem], allowSeek: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(allowSeek ? "字幕历史记录（点击任意一句跳转回听）" : "字幕历史记录")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !items.isEmpty {
                    Text("共 \(items.count) 条")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            if items.isEmpty {
                Spacer()
                Text("暂无字幕记录")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(items.reversed()) { entry in
                    Button {
                        if allowSeek, let seekTime = entry.seekTime {
                            player.seek(to: seekTime)
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Text(entry.timestampLabel)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(allowSeek && entry.seekTime != nil ? AppTheme.utilitySlate : AppTheme.textSecondary)
                                .padding(.top, 2)
                                .frame(minWidth: 52, alignment: .leading)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: entry.text)
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .textSelection(.enabled)
                                    .multilineTextAlignment(.leading)

                                Text(entry.sourceLabel)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary.opacity(0.75))
                            }
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
    }

    private func scheduleResumeHint() {
        resumeScrollWorkItem?.cancel()
        let work = DispatchWorkItem {}
        resumeScrollWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    private func openSpeechPrivacySettings() {
        #if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition") {
            openURL(url)
        }
        #elseif os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
        #endif
    }

    private func copyTrackInfo(_ text: String) {
        guard !text.isEmpty else { return }
        writeToClipboard(text)
        copiedTrackFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            copiedTrackFeedback = false
        }
    }

    private func copyTrackHistoryRow(_ entry: TrackHistoryEntry) {
        writeToClipboard("\(entry.title) — \(entry.stationName)")
        copiedTrackRowID = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedTrackRowID == entry.id {
                copiedTrackRowID = nil
            }
        }
    }

    private func copyHistoryListText(_ text: String) {
        guard !text.isEmpty else { return }
        writeToClipboard(text)
        copiedHistoryListFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            copiedHistoryListFeedback = false
        }
    }

    private func copyFullSubtitles(_ text: String) {
        guard !text.isEmpty else { return }
        writeToClipboard(text)
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            copiedFeedback = false
        }
    }

    private func writeToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
