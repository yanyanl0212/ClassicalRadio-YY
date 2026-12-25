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

    // 视图模式（电台 3 态：默认 / 小字幕 / 大字幕；播客 3 态：默认小字幕 / 大字幕 / 单集介绍）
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

    // MARK: - 统一顶部导航栏（左返回/关闭 · 中轻量标题 · 右按态菜单）

    private func isSubModeActive(for item: PlaybackItem) -> Bool {
        item.isLive ? isLiveSubtitleExpanded : (isPodcastSubtitleExpanded || showEpisodeNotes)
    }

    private func playerHeader(for item: PlaybackItem) -> some View {
        let inSubMode = isSubModeActive(for: item)

        return ZStack {
            // 中间轻量辅助文字
            if item.isLive {
                HStack(spacing: 6) {
                    Text(verbatim: item.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                    HStack(spacing: 3) {
                        Circle()
                            .fill(AppTheme.liveBadge)
                            .frame(width: 5.5, height: 5.5)
                        Text("LIVE")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AppTheme.liveBadge)
                    }
                }
                .padding(.horizontal, 68)
            } else {
                Text(verbatim: showEpisodeNotes ? "单集介绍" : item.subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 68)
            }

            // 左右按钮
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
        .frame(height: 50)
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

                    Divider()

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
                        showingFavoritesSheet = true
                    } label: {
                        Label("收藏夹 (\(favorites.tracks.count))", systemImage: "heart.text.square")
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
                        .help(copiedFeedback ? "已复制" : "复制字幕全文")
                        .accessibilityLabel("复制字幕全文")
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
                        .help("转写语言设置")
                        .accessibilityLabel("转写语言设置")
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

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showEpisodeNotes = true
                        }
                    } label: {
                        Label("单集介绍", systemImage: "doc.text")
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

    // MARK: - 电台全屏播放详情页（3 态：默认 / 小字幕 / 大字幕）

    private func liveRadioBody(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            if isLiveSubtitleExpanded {
                // 大字幕态：字幕在页面上方（左对齐，可滚动）
                liveExpandedSubtitleStage(for: item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 曲目名与 LIVE · 电台名沉到主控行正上方
                liveTrackDockedFooter(for: item)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
            } else {
                Spacer(minLength: 16)

                // 默认态 / 小字幕态：居中曲目主副标题
                liveCenteredTrackStage(for: item)
                    .padding(.horizontal, 28)

                // 小字幕态：曲目下方 2 行紧凑字幕预览卡片
                if transcriber.isActive {
                    liveCompactSubtitleCard(for: item)
                        .padding(.horizontal, 24)
                        .padding(.top, 26)
                }

                Spacer(minLength: 24)
            }

            // 主控行：左 heart（常驻） · 中 大号实心圆播放/暂停 · 右 AirPlay 投送
            liveTransportRow(for: item)
                .padding(.horizontal, 36)

            // 最底行：2 颗平行轻图标（无底栏背景/分割线，拉开留白）
            HStack(spacing: 48) {
                bottomUtilityIconButton(
                    icon: transcriber.isActive ? "captions.bubble.fill" : "captions.bubble",
                    label: "字幕",
                    isActive: transcriber.isActive
                ) {
                    toggleLiveTranscription(for: item)
                }

                bottomUtilityIconButton(
                    icon: player.isSleepTimerActive ? "alarm.fill" : "moon",
                    label: player.sleepRemainingText ?? "定时",
                    isActive: player.isSleepTimerActive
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
            .padding(.top, 26)
            .padding(.bottom, 30)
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

        return VStack(spacing: 8) {
            if raw.isEmpty {
                Text(verbatim: item.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Text(item.subtitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(verbatim: parsed.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .textSelection(.enabled)

                if let artist = parsed.subtitle {
                    Text(verbatim: artist)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func liveTrackDockedFooter(for item: PlaybackItem) -> some View {
        let raw = (player.currentTrackTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = splitTrackTitle(raw)

        return VStack(alignment: .leading, spacing: 4) {
            if !raw.isEmpty {
                Text(verbatim: parsed.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Text("LIVE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.liveBadge)
                Text("·")
                    .foregroundStyle(AppTheme.textSecondary)
                Text(verbatim: parsed.subtitle ?? item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func liveCompactSubtitleCard(for item: PlaybackItem) -> some View {
        let current = transcriber.currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = transcriber.previousSentence.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                healthStatusBadge

                Spacer()

                Button {
                    showingSubtitleSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13.5))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("字幕设置")
                .popover(isPresented: $showingSubtitleSettings, arrowEdge: .bottom) {
                    subtitleSettingsPopover(forLive: true)
                        #if os(iOS)
                        .presentationCompactAdaptation(.popover)
                        #endif
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isLiveSubtitleExpanded = true
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("展开大字幕")
            }

            VStack(alignment: .leading, spacing: 4) {
                if !current.isEmpty {
                    if !previous.isEmpty && previous != current {
                        Text(verbatim: previous)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary.opacity(0.75))
                            .lineLimit(1)
                    }
                    Text(verbatim: current)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
                        .font(.caption)
                        .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isLiveSubtitleExpanded = true
                }
            }

            if transcriber.healthState.canRetry {
                HStack(spacing: 10) {
                    Button("重试") {
                        transcriber.start(url: item.url, isLive: true)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .buttonStyle(.plain)

                    if let detail = transcriber.healthState.detailText, detail.contains("权限") || detail.contains("未授权") {
                        Button("打开系统设置") {
                            openSpeechPrivacySettings()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppTheme.utilityCardSoftTint)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.borderSubtle, lineWidth: 1)
                )
        )
    }

    private func liveExpandedSubtitleStage(for item: PlaybackItem) -> some View {
        let current = transcriber.currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let history = transcriber.history

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !transcriber.isActive {
                    Text("口播字幕未开启")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    if !current.isEmpty {
                        Text(verbatim: current)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineSpacing(6)
                            .textSelection(.enabled)
                    } else {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }

                    if transcriber.healthState.canRetry {
                        HStack(spacing: 12) {
                            Button("重试") {
                                transcriber.start(url: item.url, isLive: true)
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

                    if !history.isEmpty {
                        Divider().padding(.vertical, 4)

                        ForEach(history.reversed()) { entry in
                            HStack(alignment: .top, spacing: 10) {
                                Text(entry.timestampLabel)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(AppTheme.textSecondary.opacity(0.7))
                                    .frame(width: 52, alignment: .leading)
                                Text(verbatim: entry.text)
                                    .font(.system(size: 13))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                    .opacity(hasTrack ? 1.0 : 0.3)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!hasTrack)
            .help(hasTrack ? (isSaved ? "已收藏当前曲目" : "收藏当前曲目") : "当前电台暂无曲目信息")

            Spacer()

            primaryPlayPauseCircle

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
                        // 大字幕态：上方可滚动时间轴字幕 / 实时转写
                        podcastExpandedSubtitleStage(for: item)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // 单集名与播客名沉到进度条正上方
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: item.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Text(verbatim: item.subtitle)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 12)
                    } else {
                        Spacer(minLength: 16)

                        // 默认 / 小字幕态：居中单集标题 + 轻量副标「播客名 · 时长 · 单集介绍 ›」
                        VStack(spacing: 10) {
                            Text(verbatim: item.title)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .textSelection(.enabled)

                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showEpisodeNotes = true
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    let durationPart = notesPayload?.metadataLine ?? ""
                                    let subtitleParts = [item.subtitle, durationPart.isEmpty ? nil : durationPart]
                                        .compactMap { $0 }
                                        .joined(separator: " · ")
                                    Text(verbatim: "\(subtitleParts) · 单集介绍")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(AppTheme.textSecondary)
                                        .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(AppTheme.textSecondary.opacity(0.8))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 28)

                        // 开启字幕时，下方展示 2 行小字幕预览卡片
                        if player.subtitlesEnabled && (player.hasTimedTranscript || transcriber.isActive || !player.displayedCurrentLine.isEmpty) {
                            podcastCompactSubtitleCard(for: item)
                                .padding(.horizontal, 24)
                                .padding(.top, 26)
                        }

                        Spacer(minLength: 24)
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

            // 严格对称 5 槽主控行（确保大圆播放/暂停死死水平居中）
            podcastTransportRow
                .padding(.horizontal, 28)

            // 最底行 4 颗轻图标（单集介绍态下隐藏）
            if !showEpisodeNotes {
                HStack(spacing: 0) {
                    VStack(spacing: 3) {
                        AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                            .frame(width: 24, height: 24)
                        Text("投送")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)

                    bottomUtilityIconButton(
                        icon: player.subtitlesEnabled ? "captions.bubble.fill" : "captions.bubble",
                        label: "字幕",
                        isActive: player.subtitlesEnabled
                    ) {
                        player.subtitlesEnabled.toggle()
                        if player.subtitlesEnabled && !player.hasTimedTranscript && !transcriber.isActive {
                            transcriber.start(url: item.url, isLive: false)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    bottomUtilityIconButton(
                        icon: "list.bullet.rectangle.portrait",
                        label: "待播与历史",
                        isActive: !player.podcastQueue.isEmpty
                    ) {
                        showingPodcastQueueSheet = true
                    }
                    .frame(maxWidth: .infinity)

                    bottomUtilityIconButton(
                        icon: player.isSleepTimerActive ? "alarm.fill" : "moon",
                        label: player.sleepRemainingText ?? "定时",
                        isActive: player.isSleepTimerActive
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
                .padding(.horizontal, 18)
                .padding(.top, 22)
                .padding(.bottom, 28)
            } else {
                Spacer()
                    .frame(height: 28)
            }
        }
    }

    private func podcastCompactSubtitleCard(for item: PlaybackItem) -> some View {
        let current = player.displayedCurrentLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = player.displayedPreviousLine.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(player.hasTimedTranscript ? "官方时间轴字幕" : transcriber.healthState.badgeTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(AppTheme.utilitySlate)
            }

            if !current.isEmpty {
                if !previous.isEmpty && previous != current {
                    Text(verbatim: previous)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.72))
                        .lineLimit(1)
                }
                Text(verbatim: current)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if player.isLoadingTranscript {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("正在加载官方时间轴字幕…")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                Text(transcriber.isActive ? (transcriber.healthState.detailText ?? "正在聆听…") : "点击开启字幕或查看全文")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppTheme.utilityCardSoftTint)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.borderSubtle, lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                isPodcastSubtitleExpanded = true
            }
        }
    }

    @ViewBuilder
    private func podcastExpandedSubtitleStage(for item: PlaybackItem) -> some View {
        if player.isLoadingTranscript {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在加载官方时间轴字幕…")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        } else if player.hasTimedTranscript {
            syncedPodcastLyricsList
        } else {
            VStack(spacing: 0) {
                HStack {
                    healthStatusBadge
                    Spacer()
                    Button(transcriber.isActive ? "停止转写" : "启用实时转写") {
                        if transcriber.isActive {
                            transcriber.stop()
                        } else {
                            transcriber.start(url: item.url, isLive: false)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(transcriber.isActive ? .white : AppTheme.utilitySlate)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(transcriber.isActive ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                    )
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)

                Divider()

                historyListView(items: player.subtitleHistoryItems, allowSeek: true)
            }
        }
    }

    private var syncedPodcastLyricsList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(player.transcriptCues.enumerated()), id: \.element.id) { index, cue in
                            let isActive = player.activeCueIndex == index
                            Button {
                                player.seek(to: cue.startTime)
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(cue.formattedStartTime)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(isActive ? AppTheme.utilitySlate : AppTheme.textSecondary.opacity(0.6))
                                        .frame(width: 44, alignment: .leading)
                                        .padding(.top, 4)

                                    Text(verbatim: cue.text)
                                        .font(isActive ? .title3.weight(.bold) : .body)
                                        .foregroundStyle(isActive ? AppTheme.textPrimary : AppTheme.textSecondary.opacity(0.75))
                                        .lineSpacing(5)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 20)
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

    /// 严格对称 5 槽布局：确保大圆「播放/暂停」死死在水平正中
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

            primaryPlayPauseCircle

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

    // MARK: - 共用主按钮与底部轻图标

    private var primaryPlayPauseCircle: some View {
        Button {
            player.togglePlayPause()
        } label: {
            ZStack {
                Circle()
                    .fill(AppTheme.utilitySlate)
                    .frame(width: 60, height: 60)
                    .shadow(color: AppTheme.utilitySlate.opacity(0.24), radius: 10, x: 0, y: 4)

                if player.isBuffering && player.isPlaying {
                    ProgressView()
                        .tint(.white)
                        .controlSize(.small)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: player.isPlaying ? 0 : 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }

    private func bottomUtilityIconButton(
        icon: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? AppTheme.utilitySlate : AppTheme.textSecondary)
                    .frame(height: 24)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isActive ? AppTheme.utilitySlate : AppTheme.textSecondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - 字幕设置浮层（原生 .menu 下拉选择 5 种语言 + 电台延迟微调）

    private func subtitleSettingsPopover(forLive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("字幕设置")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)

            HStack {
                Text("识别语言")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Picker("识别语言", selection: $transcriber.selectedLanguage) {
                    ForEach(SpeechLanguage.allCases) { lang in
                        Text(lang.label).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .onChange(of: transcriber.selectedLanguage) { _, _ in
                    transcriber.restartIfActive(url: player.currentItem?.url, isLive: forLive)
                }
            }

            if forLive {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("电台延迟微调")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Text("\(Int(transcriber.liveDelaySeconds))s")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(AppTheme.utilitySlate)
                    }

                    Slider(value: $transcriber.liveDelaySeconds, in: 0...25, step: 1)
                        .tint(AppTheme.utilitySlate)

                    HStack {
                        Button("-2s") { transcriber.adjustLiveDelay(by: -2) }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.bordered)
                        Button("+2s") { transcriber.adjustLiveDelay(by: 2) }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.bordered)
                        Spacer()
                        Button("自动") { transcriber.autoCalibrateLiveDelay() }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.bordered)
                    }
                    .tint(AppTheme.utilitySlate)
                }
            }
        }
        .padding(14)
        .frame(width: 260)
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

    // MARK: - 状态徽标 & 历史列表辅助

    private var healthStatusBadge: some View {
        HStack(spacing: 6) {
            switch transcriber.healthState {
            case .preparing:
                ProgressView().controlSize(.mini)
            case .listening:
                Circle().fill(AppTheme.statusPositive).frame(width: 7, height: 7)
            case .paused, .idle, .silenceOrMusic:
                Circle().fill(AppTheme.textSecondary.opacity(0.6)).frame(width: 7, height: 7)
            case .stalled:
                Circle().fill(AppTheme.warningAmber).frame(width: 7, height: 7)
            case .interrupted:
                Circle().fill(AppTheme.destructive).frame(width: 7, height: 7)
            }

            Text(transcriber.healthState.badgeTitle)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(badgeForegroundColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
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

    private func historyListView(items: [SubtitleHistoryItem], allowSeek: Bool) -> some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView("暂无字幕记录", systemImage: "captions.bubble")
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

                            Text(verbatim: entry.text)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textPrimary)
                                .textSelection(.enabled)
                                .multilineTextAlignment(.leading)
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

    // MARK: - Helpers

    private func toggleLiveTranscription(for item: PlaybackItem) {
        if transcriber.isActive {
            transcriber.stop()
            isLiveSubtitleExpanded = false
        } else {
            transcriber.start(url: item.url, isLive: true)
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
