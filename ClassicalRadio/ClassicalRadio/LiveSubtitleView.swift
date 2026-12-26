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

    private static let podcastSpeedOptions: [Float] = [0.5, 0.8, 1.0, 1.25, 1.5]

    // 视图模式（电台 3 态：默认 / 小字幕 / 大字幕；播客 3 态：默认小字幕 / 大字幕 / 关于本集）
    @State private var isLiveSubtitleExpanded = false
    @State private var isPodcastSubtitleExpanded = false
    @State private var showEpisodeNotes = false
    @State private var activeEpisodeNotes: EpisodeNotesPayload?

    // 弹窗与浮层
    @State private var showingFavoritesSheet = false
    @State private var showingPodcastQueueSheet = false
    @State private var showingTrackHistorySheet = false
    @State private var showingSubtitleHistorySheet = false
    @State private var showingSubtitleSettings = false
    @State private var showingSleepTimer = false

    // 延迟滑块交互态
    @State private var isDelayManuallyAdjusted = false
    @State private var delayDragStartValue: Double?
    @State private var delayDragDirection: Int = 0 // -1 提前, 1 延后, 0 静止

    // 交互反馈
    @State private var copiedFeedback = false
    @State private var copiedTrackRowID: UUID?
    @State private var copiedHistoryListFeedback = false
    @State private var openingAppleMusicKey: String?
    @State private var subtitleSortNewestFirst = true
    @State private var isDraggingPodcastSlider = false
    @State private var podcastSliderValue: Double = 0
    @State private var isUserScrolling = false
    @State private var resumeScrollWorkItem: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 0) {
            if let item = player.currentItem {
                playerHeader(for: item)
                if item.isLive {
                    liveRadioBody(for: item)
                } else {
                    podcastBody(for: item)
                }
            } else {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                ContentUnavailableView("当前没有正在播放的内容", systemImage: "captions.bubble")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(AppTheme.miniPlayerBackground.ignoresSafeArea())
        .tint(AppTheme.utilitySlate)
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 680, idealHeight: 740)
        #endif
        .onAppear {
            activeEpisodeNotes = player.currentItem.flatMap { EpisodeNotesPayload.from(playbackItem: $0) }
        }
        .onChange(of: player.currentItem) { _, newItem in
            handleItemChanged(newItem)
        }
        .sheet(isPresented: $showingFavoritesSheet) {
            FavoritesView()
        }
        .sheet(isPresented: $showingPodcastQueueSheet) {
            PodcastQueueAndHistoryView()
        }
        .sheet(isPresented: $showingTrackHistorySheet) {
            liveTrackHistorySheet
        }
        .sheet(isPresented: $showingSubtitleHistorySheet) {
            liveSubtitleHistorySheet
        }
    }

    private func handleItemChanged(_ newItem: PlaybackItem?) {
        activeEpisodeNotes = newItem.flatMap { EpisodeNotesPayload.from(playbackItem: $0) }
        isDraggingPodcastSlider = false
        podcastSliderValue = 0
        if newItem?.isLive == true {
            showEpisodeNotes = false
            isPodcastSubtitleExpanded = false
        } else {
            isLiveSubtitleExpanded = false
        }
    }

    // MARK: - 统一顶部导航栏（左返回/关闭 · 中 15pt Semibold 标题 · 右按态菜单）

    private func isSubModeActive(for item: PlaybackItem) -> Bool {
        item.isLive ? isLiveSubtitleExpanded : (isPodcastSubtitleExpanded || showEpisodeNotes)
    }

    private func playerHeader(for item: PlaybackItem) -> some View {
        let inSubMode = isSubModeActive(for: item)

        return ZStack {
            if item.isLive {
                HStack(spacing: 6) {
                    Text(verbatim: item.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .lineLimit(1)
                    HStack(spacing: 3.5) {
                        Circle()
                            .fill(AppTheme.liveBadge)
                            .frame(width: 6, height: 6)
                        Text("LIVE")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(AppTheme.liveBadge)
                    }
                }
                .padding(.horizontal, 74)
            } else {
                Text(verbatim: showEpisodeNotes ? "关于本集" : item.subtitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .lineLimit(1)
                    .padding(.horizontal, 74)
            }

            HStack {
                Button {
                    if inSubMode {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if item.isLive {
                                isLiveSubtitleExpanded = false
                            } else if showEpisodeNotes {
                                showEpisodeNotes = false
                            } else {
                                isPodcastSubtitleExpanded = false
                            }
                        }
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: inSubMode ? "chevron.left" : "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                #if os(macOS)
                .keyboardShortcut(.cancelAction)
                #endif
                .help(inSubMode ? "返回" : "收起")
                .accessibilityLabel(inSubMode ? "返回" : "收起")

                Spacer()

                headerTrailingAction(for: item)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
    }

    @ViewBuilder
    private func headerTrailingAction(for item: PlaybackItem) -> some View {
        if item.isLive {
            if isLiveSubtitleExpanded {
                Button {
                    showingSubtitleSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("字幕设置")
                .accessibilityLabel("字幕设置")
                .popover(isPresented: $showingSubtitleSettings, arrowEdge: .top) {
                    subtitleSettingsPopover(forLive: true)
                        #if os(iOS)
                        .presentationCompactAdaptation(.popover)
                        #endif
                }
            } else {
                Menu {
                    let rawTitle = (player.currentTrackTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    Button {
                        openInAppleMusicDecoupled(rawTitle: rawTitle, key: "live-header-am")
                    } label: {
                        Label("在 Apple Music 中打开", systemImage: "arrow.up.right.square")
                    }
                    .disabled(rawTitle.isEmpty)

                    Button {
                        writeToClipboard(rawTitle)
                    } label: {
                        Label("复制当前曲名", systemImage: "doc.on.doc")
                    }
                    .disabled(rawTitle.isEmpty)

                    Divider()

                    Button {
                        showingTrackHistorySheet = true
                    } label: {
                        Label("曲目历史", systemImage: "music.note.list")
                    }

                    Button {
                        showingSubtitleHistorySheet = true
                    } label: {
                        Label("字幕历史", systemImage: "text.alignleft")
                    }

                    Button {
                        showingFavoritesSheet = true
                    } label: {
                        Label("收藏的曲目 (\(favorites.tracks.count))", systemImage: "heart.text.square")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                #endif
                .tint(AppTheme.utilitySlate)
                .help("更多")
                .accessibilityLabel("更多")
            }
        } else {
            if showEpisodeNotes {
                Color.clear
                    .frame(width: 36, height: 36)
            } else if isPodcastSubtitleExpanded {
                HStack(spacing: 4) {
                    let copyableText = player.copyAllSubtitlesToClipboard()
                    if !copyableText.isEmpty {
                        Button {
                            copyFullSubtitles(copyableText)
                        } label: {
                            Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(copiedFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                                .frame(width: 34, height: 34)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(copiedFeedback ? "已复制" : "复制全文")
                        .accessibilityLabel("复制全文")
                    }

                    if !player.hasTimedTranscript {
                        Button {
                            showingSubtitleSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(AppTheme.utilitySlate)
                                .frame(width: 34, height: 34)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("识别语言")
                        .accessibilityLabel("识别语言")
                        .popover(isPresented: $showingSubtitleSettings, arrowEdge: .top) {
                            subtitleSettingsPopover(forLive: false)
                                #if os(iOS)
                                .presentationCompactAdaptation(.popover)
                                #endif
                        }
                    }
                }
            } else {
                Menu {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showEpisodeNotes = true
                        }
                    } label: {
                        Label("关于本集", systemImage: "doc.text")
                    }

                    Divider()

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
                        Label("播放倍速（\(formattedSpeed(player.playbackRate))）", systemImage: "gauge.with.needle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                #endif
                .tint(AppTheme.utilitySlate)
                .help("更多")
                .accessibilityLabel("更多")
            }
        }
    }

    // MARK: - 电台全屏播放详情页（3 态：默认 / 无框小字幕 / Apple Music 歌词式大字幕）

    private func liveRadioBody(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            if isLiveSubtitleExpanded {
                liveExpandedLyricsStage(for: item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 底部曲目与作曲家：居中对齐 + 超淡 0.5pt 分割线 + 蓝色 music.note（无 LIVE）
                liveTrackDockedFooter(for: item)
                    .padding(.bottom, 22)
            } else {
                Spacer(minLength: 20)

                // 上半区固定位置（点 CC 时 1 像素不跳动！）
                liveCenteredTrackStage(for: item)
                    .padding(.horizontal, 28)

                // 下半区预留固定高度（~88pt）无框字幕区：原地 opacity 淡入淡出
                liveBorderlessCompactSubtitleSlot(for: item)
                    .padding(.horizontal, 28)
                    .padding(.top, 28)

                Spacer(minLength: 20)
            }

            // 主控行：♡ — 68pt 大圆 ❚❚ — AirPlay（收拢左右边距 ~56pt）
            liveTransportRow(for: item)
                .padding(.horizontal, 56)

            // 最底行纯图标（无小字，左右留白 ~96pt）：方框 CC · moon.zzz
            HStack(spacing: 96) {
                bottomCCButton(isActive: transcriber.isActive && player.subtitlesEnabled) {
                    toggleLiveTranscription(for: item)
                }

                bottomPureIconButton(
                    icon: player.isSleepTimerActive ? "moon.zzz.fill" : "moon.zzz",
                    isActive: player.isSleepTimerActive,
                    accessibilityLabel: player.sleepRemainingText.map { "睡眠定时剩余 \($0)" } ?? "睡眠定时"
                ) {
                    showingSleepTimer = true
                }
                .popover(isPresented: $showingSleepTimer, arrowEdge: .bottom) {
                    SleepTimerPopoverContent(isPresented: $showingSleepTimer)
                        #if os(iOS)
                        .presentationCompactAdaptation(.popover)
                        #endif
                }
            }
            .padding(.top, 28)
            .padding(.bottom, 34)
        }
    }

    private func splitTrackTitle(_ raw: String) -> (title: String, subtitle: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", nil) }
        for separator in [" — ", " – ", " - "] {
            if let range = trimmed.range(of: separator) {
                let first = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let second = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !first.isEmpty && !second.isEmpty {
                    return (second, first)
                }
            }
        }
        return (trimmed, nil)
    }

    private func liveCenteredTrackStage(for item: PlaybackItem) -> some View {
        let raw = (player.currentTrackTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = splitTrackTitle(raw)

        return VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppTheme.radioRowHighlight)
                    .frame(width: 56, height: 56)
                Image(systemName: SourceType.radio.systemImage)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(AppTheme.radioPrimary)
            }

            VStack(spacing: 8) {
                if raw.isEmpty {
                    Text(verbatim: item.title)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Text(item.subtitle)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                } else {
                    Text(verbatim: parsed.title)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .textSelection(.enabled)

                    if let artist = parsed.subtitle {
                        Text(verbatim: artist)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func liveBorderlessCompactSubtitleSlot(for item: PlaybackItem) -> some View {
        let isVisible = transcriber.isActive && player.subtitlesEnabled
        let current = transcriber.currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = transcriber.previousSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = (transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 12) {
            if !current.isEmpty {
                if !previous.isEmpty && previous != current {
                    Text(verbatim: previous)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.68))
                        .multilineTextAlignment(.leading)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(verbatim: current)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineSpacing(5)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(nil, value: current)
            } else if !status.isEmpty {
                Text(status)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 124, maxHeight: 124, alignment: .leading)
        .contentShape(Rectangle())
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeInOut(duration: 0.22), value: isVisible)
        .onTapGesture {
            guard isVisible else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                isLiveSubtitleExpanded = true
            }
        }
    }

    private func liveExpandedLyricsStage(for item: PlaybackItem) -> some View {
        let current = transcriber.currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let history = transcriber.history
        let hasSpokenText = !current.isEmpty || !history.isEmpty
        let shouldShowStatus = transcriber.healthState.canRetry || !hasSpokenText

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if shouldShowStatus {
                        smartStatusHint(for: item, isLive: true)
                    }

                    // 正序歌词式滚动：旧句在上渐淡，最新句在下 21pt Bold 深色加粗，彻底去掉左侧时间戳
                    ForEach(Array(history.enumerated()), id: \.element.id) { index, entry in
                        let distance = max(0, history.count - index)
                        let opacity = max(0.32, 0.72 - Double(min(distance, 5)) * 0.08)
                        Text(verbatim: entry.text)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary.opacity(opacity))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                    }

                    if !current.isEmpty {
                        Text(verbatim: current)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineSpacing(7)
                            .textSelection(.enabled)
                            .id("live-bottom-anchor")
                    } else if !history.isEmpty {
                        Color.clear.frame(height: 1).id("live-bottom-anchor")
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: current) { _, _ in
                withAnimation(.easeOut(duration: 0.28)) {
                    proxy.scrollTo("live-bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: history.count) { _, _ in
                withAnimation(.easeOut(duration: 0.28)) {
                    proxy.scrollTo("live-bottom-anchor", anchor: .bottom)
                }
            }
            .onAppear {
                proxy.scrollTo("live-bottom-anchor", anchor: .bottom)
            }
        }
    }

    private func liveTrackDockedFooter(for item: PlaybackItem) -> some View {
        let raw = (player.currentTrackTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = splitTrackTitle(raw)

        return VStack(spacing: 14) {
            Rectangle()
                .fill(AppTheme.borderSubtle.opacity(0.65))
                .frame(height: 0.5)
                .padding(.horizontal, 28)

            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.radioPrimary)
                    Text(verbatim: raw.isEmpty ? item.title : parsed.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }

                if let composer = parsed.subtitle, !composer.isEmpty {
                    Text(verbatim: composer)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 28)
        }
    }

    private func liveTransportRow(for item: PlaybackItem) -> some View {
        let trackTitle = (player.currentTrackTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTrack = !trackTitle.isEmpty
        let isSaved = hasTrack && favorites.isFavorited(rawTitle: trackTitle, stationName: item.title)

        return HStack(spacing: 0) {
            Button {
                guard hasTrack else { return }
                favorites.toggleFavorite(rawTitle: trackTitle, stationName: item.title)
            } label: {
                Image(systemName: isSaved ? "heart.fill" : "heart")
                    .font(.system(size: 23, weight: .regular))
                    .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                    .opacity(hasTrack ? 1.0 : 0.3)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!hasTrack)
            .help(hasTrack ? (isSaved ? "已收藏当前曲目" : "收藏当前曲目") : "当前电台暂无曲目信息")

            Spacer()

            primaryPlayPauseCircle(size: 68)

            Spacer()

            AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                .frame(width: 44, height: 44)
        }
    }

    // MARK: - 播客全屏播放详情页（ZStack 常驻挂载，不中断转写或滚动）

    private func podcastBody(for item: PlaybackItem) -> some View {
        let notesPayload = activeEpisodeNotes ?? EpisodeNotesPayload.from(playbackItem: item)

        return VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 0) {
                    if isPodcastSubtitleExpanded {
                        podcastExpandedLyricsStage(for: item)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // 底部单集脚注：无细线（下方有进度条分界）、无小话筒图标，两行完整显示
                        VStack(spacing: 3) {
                            Text(verbatim: item.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                            Text(verbatim: item.subtitle)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 28)
                        .padding(.top, 22)
                        .padding(.bottom, 16)
                    } else {
                        Spacer(minLength: 20)

                        // 上半区固定位置（点 CC 时 1 像素不跳动！）
                        VStack(spacing: 18) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(AppTheme.podcastRowHighlight)
                                    .frame(width: 56, height: 56)
                                Image(systemName: SourceType.podcast.systemImage)
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(AppTheme.podcastPrimary)
                            }

                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showEpisodeNotes = true
                                }
                            } label: {
                                Text(verbatim: item.title)
                                    .font(.system(size: 21, weight: .bold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                            }
                            .buttonStyle(.plain)
                            .help("查看关于本集")
                        }
                        .padding(.horizontal, 28)

                        // 下半区预留固定高度（~88pt）无框字幕区：原地 opacity 淡入淡出
                        podcastBorderlessCompactSubtitleSlot(for: item)
                            .padding(.horizontal, 28)
                            .padding(.top, 28)

                        Spacer(minLength: 20)
                    }
                }
                .opacity(showEpisodeNotes ? 0 : 1)
                .allowsHitTesting(!showEpisodeNotes)
                .accessibilityHidden(showEpisodeNotes)

                if showEpisodeNotes {
                    EpisodeNotesContentView(
                        payload: notesPayload,
                        showCloseButton: false,
                        onClose: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showEpisodeNotes = false
                            }
                        }
                    )
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 进度条（播客独有）
            podcastProgressSlider
                .padding(.horizontal, 24)
                .padding(.bottom, 18)

            // 严格对称 5 槽主控行
            podcastTransportRow
                .padding(.horizontal, 28)

            // 最底行 4 颗纯图标（无小字；关于本集态下隐藏）
            if !showEpisodeNotes {
                HStack(spacing: 0) {
                    AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                        .frame(width: 38, height: 38)
                        .frame(maxWidth: .infinity)

                    bottomCCButton(isActive: isPodcastSubtitleMasterActive) {
                        togglePodcastSubtitles(for: item)
                    }
                    .frame(maxWidth: .infinity)

                    bottomPureIconButton(
                        icon: "list.bullet",
                        isActive: false,
                        accessibilityLabel: "待播与历史"
                    ) {
                        showingPodcastQueueSheet = true
                    }
                    .frame(maxWidth: .infinity)

                    bottomPureIconButton(
                        icon: player.isSleepTimerActive ? "moon.zzz.fill" : "moon.zzz",
                        isActive: player.isSleepTimerActive,
                        accessibilityLabel: player.sleepRemainingText.map { "睡眠定时剩余 \($0)" } ?? "睡眠定时"
                    ) {
                        showingSleepTimer = true
                    }
                    .frame(maxWidth: .infinity)
                    .popover(isPresented: $showingSleepTimer, arrowEdge: .bottom) {
                        SleepTimerPopoverContent(isPresented: $showingSleepTimer)
                            #if os(iOS)
                            .presentationCompactAdaptation(.popover)
                            #endif
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 30)
            } else {
                Spacer()
                    .frame(height: 30)
            }
        }
    }

    private var isPodcastSubtitleMasterActive: Bool {
        if player.hasTimedTranscript {
            return player.subtitlesEnabled
        }
        return player.subtitlesEnabled && transcriber.isActive
    }

    private func togglePodcastSubtitles(for item: PlaybackItem) {
        if player.hasTimedTranscript {
            player.subtitlesEnabled.toggle()
        } else if !player.subtitlesEnabled || !transcriber.isActive {
            player.subtitlesEnabled = true
            if !transcriber.isActive {
                transcriber.toggle(for: item.url, isLive: false)
            }
        } else {
            player.subtitlesEnabled = false
            transcriber.stop()
        }
    }

    /// 与大窗口共用同一份已对齐句列表，返回小窗口稳定的（上一句, 当前句）
    private func resolvedPodcastCompactPair() -> (previous: String, current: String) {
        if player.hasTimedTranscript, !player.transcriptCues.isEmpty {
            guard let idx = player.activeCueIndex, idx >= 0, idx < player.transcriptCues.count else {
                return ("", "")
            }
            let current = player.transcriptCues[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
            let previous = idx > 0
                ? player.transcriptCues[idx - 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            return (previous == current ? "" : previous, current)
        }

        let history = transcriber.history
        let displayedCurrent = player.displayedCurrentLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let liveCurrent = transcriber.currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)

        // 当前句优先取稳定展示句；短暂停顿清空时回退到历史最后一句，避免瞬间空白或被覆盖闪烁
        let current: String
        if !displayedCurrent.isEmpty {
            current = displayedCurrent
        } else if !liveCurrent.isEmpty {
            current = liveCurrent
        } else {
            current = history.last?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        let displayedPrevious = player.displayedPreviousLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous: String
        if !displayedPrevious.isEmpty && displayedPrevious != current {
            previous = displayedPrevious
        } else if let prevEntry = history.reversed().first(where: {
            let text = $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !text.isEmpty && text != current
        }) {
            previous = prevEntry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            previous = ""
        }

        return (previous, current)
    }

    private func podcastBorderlessCompactSubtitleSlot(for item: PlaybackItem) -> some View {
        let isVisible = player.subtitlesEnabled && (player.hasTimedTranscript || transcriber.isActive || !player.displayedCurrentLine.isEmpty)
        let pair = resolvedPodcastCompactPair()
        let previous = pair.previous
        let current = pair.current
        let status = (transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 12) {
            if !current.isEmpty {
                if !previous.isEmpty {
                    Text(verbatim: previous)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.65))
                        .lineSpacing(3.5)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(verbatim: current)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineSpacing(4.5)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .minimumScaleFactor(0.94)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(nil, value: current)
            } else if player.isLoadingTranscript {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在加载官方字幕…")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if transcriber.isActive && !status.isEmpty {
                Text(status)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 138, maxHeight: 184, alignment: .leading)
        .clipped()
        .contentShape(Rectangle())
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .animation(.easeInOut(duration: 0.22), value: isVisible)
        .onTapGesture {
            guard isVisible else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                isPodcastSubtitleExpanded = true
            }
        }
    }

    @ViewBuilder
    private func podcastExpandedLyricsStage(for item: PlaybackItem) -> some View {
        if player.isLoadingTranscript {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在加载官方字幕…")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        } else if player.hasTimedTranscript {
            syncedPodcastLyricsList
        } else {
            let current = transcriber.currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayedTrimmed = player.displayedCurrentLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let dedupeTarget = displayedTrimmed.isEmpty ? current : displayedTrimmed
            let rawHistory = transcriber.history
            let history: [SubtitleHistoryItem] = {
                if !dedupeTarget.isEmpty,
                   let lastText = rawHistory.last?.text.trimmingCharacters(in: .whitespacesAndNewlines),
                   lastText == dedupeTarget {
                    return Array(rawHistory.dropLast())
                }
                return rawHistory
            }()
            let hasSpokenText = !current.isEmpty || !history.isEmpty
            let shouldShowStatus = transcriber.healthState.canRetry || !hasSpokenText

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if shouldShowStatus {
                            smartStatusHint(for: item, isLive: false)
                        }

                        // 与电台一致的 Apple Music 歌词式正序滚动（无左侧时间戳、无纯黑条、点句跳转）
                        ForEach(Array(history.enumerated()), id: \.element.id) { index, entry in
                            let distance = max(0, history.count - index)
                            let opacity = max(0.32, 0.72 - Double(min(distance, 5)) * 0.08)
                            Button {
                                if let seekTime = entry.seekTime {
                                    player.seek(to: seekTime)
                                }
                            } label: {
                                Text(verbatim: entry.text)
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary.opacity(opacity))
                                    .lineSpacing(6)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if !current.isEmpty {
                            Text(verbatim: current)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineSpacing(7)
                                .textSelection(.enabled)
                                .id("podcast-bottom-anchor")
                        } else if !history.isEmpty {
                            Color.clear.frame(height: 1).id("podcast-bottom-anchor")
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: current) { _, _ in
                    withAnimation(.easeOut(duration: 0.28)) {
                        proxy.scrollTo("podcast-bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: history.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.28)) {
                        proxy.scrollTo("podcast-bottom-anchor", anchor: .bottom)
                    }
                }
                .onAppear {
                    proxy.scrollTo("podcast-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private var syncedPodcastLyricsList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(player.transcriptCues.enumerated()), id: \.element.id) { index, cue in
                            let isActive = player.activeCueIndex == index
                            let activeIndex = player.activeCueIndex ?? 0
                            let distance = abs(index - activeIndex)
                            let inactiveOpacity = max(0.32, 0.72 - Double(min(distance, 5)) * 0.08)

                            Button {
                                player.seek(to: cue.startTime)
                            } label: {
                                Text(verbatim: cue.text)
                                    .font(.system(size: isActive ? 21 : 17, weight: isActive ? .bold : .medium))
                                    .foregroundStyle(isActive ? AppTheme.textPrimary : AppTheme.textSecondary.opacity(inactiveOpacity))
                                    .lineSpacing(isActive ? 7 : 5)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8).onChanged { _ in
                        isUserScrolling = true
                        scheduleResumeHint()
                    }
                )
                .onChange(of: player.activeCueIndex) { _, newIndex in
                    guard !isUserScrolling, let newIndex else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(newIndex, anchor: .center)
                    }
                }

                if isUserScrolling, let activeIndex = player.activeCueIndex {
                    Button {
                        isUserScrolling = false
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(activeIndex, anchor: .center)
                        }
                    } label: {
                        Label("回到当前", systemImage: "arrow.down.to.line")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(AppTheme.utilitySlate))
                            .shadow(radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                }
            }
        }
    }

    private func smartStatusHint(for item: PlaybackItem, isLive: Bool) -> some View {
        let message = (transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                switch transcriber.healthState {
                case .preparing:
                    ProgressView().controlSize(.small)
                case .stalled:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.warningAmber)
                case .interrupted:
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(AppTheme.destructive)
                case .silenceOrMusic:
                    Image(systemName: "music.note")
                        .foregroundStyle(AppTheme.textSecondary)
                case .idle, .paused, .listening:
                    EmptyView()
                }

                Text(message.isEmpty ? transcriber.healthState.badgeTitle : message)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
            }

            if transcriber.healthState.canRetry {
                HStack(spacing: 12) {
                    Button("重试") {
                        transcriber.start(url: item.url, isLive: isLive)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(AppTheme.utilitySlate)

                    if let detail = transcriber.healthState.detailText, detail.contains("权限") || detail.contains("未授权") {
                        Button("打开系统设置") {
                            openSpeechPrivacySettings()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(AppTheme.utilitySlate)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var podcastProgressSlider: some View {
        VStack(spacing: 4) {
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

            HStack {
                Text(AudioPlayerManager.formatTime(isDraggingPodcastSlider ? podcastSliderValue : player.currentTime))
                Spacer()
                Text(AudioPlayerManager.formatTime(player.duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private var podcastTransportRow: some View {
        let nextEpisode = player.podcastQueue.first

        return HStack(spacing: 0) {
            Button {
                player.seek(to: 0)
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 17.5, weight: .regular))
                    .foregroundStyle(AppTheme.utilitySlate.opacity(0.8))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("回到开头重听")
            .accessibilityLabel("回到开头")

            Spacer()

            Button {
                player.skip(by: -15)
            } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("快退 15 秒")
            .accessibilityLabel("快退 15 秒")

            Spacer()

            primaryPlayPauseCircle(size: 62)

            Spacer()

            Button {
                player.skip(by: 15)
            } label: {
                Image(systemName: "goforward.15")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("快进 15 秒")
            .accessibilityLabel("快进 15 秒")

            Spacer()

            Button {
                _ = player.playNextInQueue()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 17.5, weight: .regular))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .opacity(nextEpisode == nil ? 0.3 : 1.0)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(nextEpisode == nil)
            .help(nextEpisode.map { "下一集：\($0.episode.title)" } ?? "下一集（待播队列为空）")
            .accessibilityLabel("下一集")
        }
    }

    // MARK: - 共用大圆主按钮与底行纯图标（Apple Music 风格）

    private func primaryPlayPauseCircle(size: CGFloat) -> some View {
        Button {
            player.togglePlayPause()
        } label: {
            ZStack {
                Circle()
                    .fill(AppTheme.utilitySlate)
                    .frame(width: size, height: size)
                    .shadow(color: AppTheme.utilitySlate.opacity(0.24), radius: 10, x: 0, y: 4)

                if player.isBuffering && player.isPlaying {
                    ProgressView()
                        .tint(.white)
                        .controlSize(.regular)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: player.isPlaying ? 0 : 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }

    private func bottomPureIconButton(
        icon: String,
        isActive: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.white : AppTheme.textSecondary)
                .frame(width: 38, height: 38)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(AppTheme.utilitySlate)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func bottomCCButton(isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CCBadgeIcon(isActive: isActive)
                .scaleEffect(isActive ? 1.15 : 1.08)
                .frame(width: 38, height: 38)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isActive ? "关闭字幕" : "开启字幕")
    }

    // MARK: - 字幕设置浮层 Popover（无标题 · 18pt 边距 · 单行语言 · 提前/延后动态高亮）

    private func subtitleSettingsPopover(forLive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text("识别语言")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()

                Spacer(minLength: 8)

                Picker("识别语言", selection: $transcriber.selectedLanguage) {
                    ForEach(SpeechLanguage.allCases) { lang in
                        Text(lang.label)
                            .lineLimit(1)
                            .fixedSize()
                            .tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .onChange(of: transcriber.selectedLanguage) { _, _ in
                    transcriber.restartIfActive(url: player.currentItem?.url, isLive: forLive)
                }
            }

            if forLive {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("字幕延迟")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                            .fixedSize()

                        Spacer()

                        Text("\(Int(transcriber.liveDelaySeconds))s")
                            .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(AppTheme.utilitySlate)

                        Button {
                            transcriber.autoCalibrateLiveDelay()
                            isDelayManuallyAdjusted = false
                            delayDragDirection = 0
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("自动")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(
                                    isDelayManuallyAdjusted
                                        ? AppTheme.radioRowHighlight
                                        : AppTheme.neutralChipBackground
                                )
                            )
                            .foregroundStyle(
                                isDelayManuallyAdjusted
                                    ? AppTheme.radioPrimary
                                    : AppTheme.textSecondary
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }

                    VStack(spacing: 4) {
                        Slider(
                            value: Binding(
                                get: { transcriber.liveDelaySeconds },
                                set: { newVal in
                                    if let start = delayDragStartValue {
                                        if newVal < start - 0.1 {
                                            delayDragDirection = -1
                                        } else if newVal > start + 0.1 {
                                            delayDragDirection = 1
                                        }
                                    } else {
                                        delayDragStartValue = transcriber.liveDelaySeconds
                                    }
                                    transcriber.liveDelaySeconds = newVal
                                    isDelayManuallyAdjusted = true
                                }
                            ),
                            in: 0...25,
                            step: 1,
                            onEditingChanged: { editing in
                                if editing {
                                    delayDragStartValue = transcriber.liveDelaySeconds
                                } else {
                                    delayDragStartValue = nil
                                    delayDragDirection = 0
                                }
                            }
                        )
                        .tint(AppTheme.utilitySlate)

                        HStack {
                            Text("提前")
                                .font(.system(size: 11.5, weight: delayDragDirection == -1 ? .semibold : .regular))
                                .foregroundStyle(delayDragDirection == -1 ? AppTheme.utilitySlate : AppTheme.textSecondary.opacity(0.7))
                            Spacer()
                            Text("延后")
                                .font(.system(size: 11.5, weight: delayDragDirection == 1 ? .semibold : .regular))
                                .foregroundStyle(delayDragDirection == 1 ? AppTheme.utilitySlate : AppTheme.textSecondary.opacity(0.7))
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 272)
    }

    // MARK: - 独立历史弹窗（曲目历史 / 字幕历史）

    private var liveTrackHistorySheet: some View {
        NavigationStack {
            Group {
                if player.trackHistory.isEmpty {
                    ContentUnavailableView("暂无曲目记录", systemImage: "music.note.list")
                } else {
                    List(player.trackHistory) { entry in
                        let isSaved = favorites.isFavorited(rawTitle: entry.title, stationName: entry.stationName)
                        let isCopied = copiedTrackRowID == entry.id
                        HStack(alignment: .top, spacing: 10) {
                            Text(entry.formattedTime)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AppTheme.textSecondary)
                                .padding(.top, 2)
                                .frame(width: 56, alignment: .leading)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: entry.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .textSelection(.enabled)
                                HStack(spacing: 8) {
                                    Button {
                                        favorites.toggleFavorite(rawTitle: entry.title, stationName: entry.stationName)
                                    } label: {
                                        Label(isSaved ? "已收藏" : "收藏", systemImage: isSaved ? "heart.fill" : "heart")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        openInAppleMusicDecoupled(rawTitle: entry.title, key: entry.id.uuidString)
                                    } label: {
                                        Label("Apple Music", systemImage: "arrow.up.right.square")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(AppTheme.utilitySlate)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        copyTrackHistoryRow(entry)
                                    } label: {
                                        Label(isCopied ? "已复制" : "复制", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(isCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("曲目历史")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showingTrackHistorySheet = false }
                }
                if !player.trackHistory.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(copiedHistoryListFeedback ? "已复制" : "复制全部") {
                            copyHistoryListText(player.copyTrackHistoryToClipboard())
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 500)
        #endif
    }

    private var liveSubtitleHistorySheet: some View {
        NavigationStack {
            Group {
                if transcriber.history.isEmpty {
                    ContentUnavailableView("暂无字幕记录", systemImage: "text.alignleft")
                } else {
                    let ordered = subtitleSortNewestFirst ? Array(transcriber.history.reversed()) : transcriber.history
                    List(ordered) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Text(entry.timestampLabel)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AppTheme.textSecondary)
                                .frame(width: 52, alignment: .leading)
                            Text(verbatim: entry.text)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textPrimary)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 2)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("字幕历史")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showingSubtitleHistorySheet = false }
                }
                ToolbarItemGroup(placement: .automatic) {
                    Button(subtitleSortNewestFirst ? "最新在前" : "最早在前") {
                        subtitleSortNewestFirst.toggle()
                    }
                    if !transcriber.history.isEmpty {
                        Button(copiedFeedback ? "已复制" : "复制全部") {
                            copyFullSubtitles(player.copySpeechSubtitlesToClipboard(newestFirst: subtitleSortNewestFirst))
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 500)
        #endif
    }

    // MARK: - Helpers

    private func toggleLiveTranscription(for item: PlaybackItem) {
        if transcriber.isActive && player.subtitlesEnabled {
            player.subtitlesEnabled = false
            transcriber.stop()
            isLiveSubtitleExpanded = false
        } else {
            player.subtitlesEnabled = true
            if !transcriber.isActive {
                transcriber.toggle(for: item.url, isLive: true)
            }
        }
    }

    private func formattedSpeed(_ rate: Float) -> String {
        if abs(rate - 1.0) < 0.01 { return "1x" }
        if abs(rate - 0.5) < 0.01 { return "0.5x" }
        if abs(rate - 0.8) < 0.01 { return "0.8x" }
        if abs(rate - 1.25) < 0.01 { return "1.25x" }
        if abs(rate - 1.5) < 0.01 { return "1.5x" }
        return String(format: "%.2gx", rate)
    }

    private func scheduleResumeHint() {
        resumeScrollWorkItem?.cancel()
        let work = DispatchWorkItem {}
        resumeScrollWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    private func openInAppleMusicDecoupled(rawTitle: String, key: String) {
        guard !rawTitle.isEmpty, openingAppleMusicKey != key else { return }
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
