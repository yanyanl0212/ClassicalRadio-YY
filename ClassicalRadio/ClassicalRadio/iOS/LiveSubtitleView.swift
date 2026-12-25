import SwiftUI
import UIKit

struct LiveSubtitleView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    private static let podcastSpeedOptions: [Float] = [0.5, 0.8, 1.0, 1.25, 1.5]
    private static let cueListSpace = "cueList"
    private static let browseTimeout = Duration.seconds(4)

    @State private var copiedFeedback = false
    @State private var isSentenceCopied = false
    @State private var copiedHistoryListFeedback = false
    @State private var subtitleSortNewestFirst = false
    /// 播客字幕窗口内的独立进度条拖拽状态
    @State private var isDraggingPodcastSlider = false
    @State private var podcastSliderValue: Double = 0
    @State private var showingPodcastQueueSheet = false
    @State private var isHoveringCloseButton = false
    @State private var isUserScrolling = false
    @State private var centeredCueIndex: Int?
    @State private var returnToActiveCueTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            sheetMainBody
                .navigationTitle(player.currentItem?.isLive == true ? "实时字幕" : "播客字幕")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                    if player.currentItem?.isLive == false {
                        ToolbarItem(placement: .topBarTrailing) {
                            playlistButton
                        }
                    }
                }
                .onChange(of: player.currentItem) { _, _ in
                    resetPodcastSlider()
                }
                .sheet(isPresented: $showingPodcastQueueSheet) {
                    PodcastQueueAndHistoryView()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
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
        .help("关闭")
        .accessibilityLabel("关闭")
    }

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
        .overlay(alignment: .bottom) {
            if isSentenceCopied {
                Label("已复制", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.surfaceBackground)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(AppTheme.utilitySlate))
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .tint(AppTheme.utilitySlate)
    }

    private func resetPodcastSlider() {
        isDraggingPodcastSlider = false
        podcastSliderValue = 0
    }

    // MARK: - 播客字幕视图（进度条 + 多档倍速 + 官方字幕优先）

    private func podcastLyricsContent(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            // 顶部节目信息 + 倍速 + 播放控制行（与播客主界面一致的向后 15s / 播放 / 向前 15s / 播放下一集）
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
                        speedMenu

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

            Divider()

            subtitleControlBar(for: item)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 电台与播客共用：字幕识别 / 语言；自带字幕的播客不需要识别
    private func subtitleControlBar(for item: PlaybackItem) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if item.isLive || !(player.hasTimedTranscript || player.isLoadingTranscript) {
                    chip(transcriber.isActive ? "停止字幕识别" : "开启字幕识别", isOn: transcriber.isActive) {
                        transcriber.toggle(for: item.url, isLive: item.isLive)
                    }

                    Menu {
                        Picker("语言", selection: languageSelection(for: item)) {
                            ForEach(SpeechLanguage.allCases) { lang in
                                Text(lang.label).tag(lang)
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(transcriber.selectedLanguage.label)
                            Image(systemName: "chevron.down")
                                .imageScale(.small)
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                    }
                    .accessibilityLabel("语言")
                }

                if !item.isLive && player.hasTimedTranscript {
                    copyAllButton
                }
            }
        }
    }

    private func languageSelection(for item: PlaybackItem) -> Binding<SpeechLanguage> {
        Binding(
            get: { transcriber.selectedLanguage },
            set: { language in
                store.setSpeechLanguage(language, for: item.subscriptionID)
                transcriber.selectedLanguage = language
                transcriber.restartIfActive(url: item.url, isLive: item.isLive)
            }
        )
    }

    private func chip(
        _ title: String,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground))
                .foregroundStyle(isOn ? AppTheme.surfaceBackground : AppTheme.utilitySlate)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var lockButton: some View {
        Button {
            player.isSubtitleLocked.toggle()
        } label: {
            Image(systemName: player.isSubtitleLocked ? "lock.fill" : "lock.open")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 32, height: 32)
                .background(Circle().fill(player.isSubtitleLocked ? AppTheme.utilityActiveBackground : AppTheme.utilitySoftBackground))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isSubtitleLocked ? "解除锁定字幕" : "锁定当前句")
    }

    private var copyAllButton: some View {
        Button {
            copyFullSubtitles(player.copyAllSubtitlesToClipboard())
        } label: {
            Label(
                copiedFeedback ? "已复制" : "复制全文",
                systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
            )
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(copiedFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
            )
            .foregroundStyle(copiedFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
        }
        .buttonStyle(.plain)
        .disabled(player.subtitleHistoryItems.isEmpty && player.displayedCurrentLine.isEmpty)
    }

    private var playlistButton: some View {
        Button {
            showingPodcastQueueSheet = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "list.number")
                if !player.podcastQueue.isEmpty {
                    Text("\(player.podcastQueue.count)")
                        .font(.caption.weight(.medium))
                }
            }
            .foregroundStyle(AppTheme.utilitySlate)
        }
        .accessibilityLabel("播放列表与历史")
    }

    private var speedMenu: some View {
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
            Text(formattedSpeed(player.playbackRate))
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.utilitySlate)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(AppTheme.utilitySlate, lineWidth: 1))
        }
        .fixedSize()
        .accessibilityLabel("播放倍速")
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
        GeometryReader { geometry in
            let centerY = geometry.size.height / 2

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 20) {
                        ForEach(Array(player.transcriptCues.enumerated()), id: \.element.id) { index, cue in
                            cueRow(cue, isActive: player.activeCueIndex == index, isCentered: centeredCueIndex == index)
                                .background {
                                    GeometryReader { row in
                                        Color.clear.preference(
                                            key: CueDistanceKey.self,
                                            value: [index: abs(row.frame(in: .named(Self.cueListSpace)).midY - centerY)]
                                        )
                                    }
                                }
                        }
                    }
                    // Leaves room for the play button.
                    .padding(.horizontal, 60)
                    // The first and last lines can reach the center too.
                    .padding(.vertical, centerY)
                }
                .coordinateSpace(.named(Self.cueListSpace))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6).onChanged { _ in
                        isUserScrolling = true
                        scheduleReturnToActiveCue(proxy)
                    }
                )
                .onPreferenceChange(CueDistanceKey.self) { distances in
                    guard isUserScrolling else { return }
                    centeredCueIndex = distances.min { $0.value < $1.value }?.key
                    // The list keeps moving after the finger lifts, so wait again from here.
                    scheduleReturnToActiveCue(proxy)
                }
                .onChange(of: player.activeCueIndex) { _, _ in
                    guard !isUserScrolling else { return }
                    scrollToActiveCue(proxy)
                }
                .onAppear {
                    scrollToActiveCue(proxy)
                }
                .onDisappear(perform: stopBrowsing)
            }
            .background {
                if centeredCueIndex != nil {
                    Rectangle()
                        .fill(AppTheme.utilitySlate.opacity(0.22))
                        .frame(height: 1)
                }
            }
            .overlay(alignment: .trailing) {
                if let index = centeredCueIndex, player.transcriptCues.indices.contains(index) {
                    playFromCueButton(player.transcriptCues[index])
                }
            }
            .overlay(alignment: .topTrailing) {
                lockButton
                    .padding(12)
            }
        }
    }

    private func cueRow(_ cue: TranscriptCue, isActive: Bool, isCentered: Bool) -> some View {
        Text(verbatim: cue.text)
            .font(isActive ? .title3.weight(.bold) : .body.weight(.medium))
            .foregroundStyle(isActive || isCentered ? AppTheme.textPrimary : AppTheme.textSecondary.opacity(0.48))
            .lineSpacing(4)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .contextMenu { sentenceMenu(text: cue.text, seekTime: cue.startTime) }
            .id(cue.id)
            .animation(.easeInOut(duration: 0.25), value: isActive)
    }

    /// Sits at the right end of the line while the user drags. Shows the time of the centered cue and plays from it.
    private func playFromCueButton(_ cue: TranscriptCue) -> some View {
        Button {
            stopBrowsing()
            player.seek(to: cue.startTime)
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.surfaceBackground)
                .frame(width: 32, height: 32)
                .background(Circle().fill(AppTheme.utilitySlate))
                .frame(width: 56, height: 56)
                .overlay(alignment: .bottom) {
                    Text(cue.formattedStartTime)
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .fixedSize()
                        .offset(y: 4)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("从 \(cue.formattedStartTime) 播放")
    }

    private func noOfficialTranscriptFallback(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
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
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        if !previousText.isEmpty {
                            Text(verbatim: previousText)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textSecondary.opacity(0.62))
                                .lineLimit(2)
                                .contextMenu { sentenceMenu(text: previousText, seekTime: nil) }
                        }

                        if !currentText.isEmpty {
                            Text(verbatim: currentText)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineSpacing(4)
                                .contextMenu { sentenceMenu(text: currentText, seekTime: nil) }
                                .contentTransition(.opacity)
                                .animation(.easeInOut(duration: 0.2), value: currentText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    lockButton
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(AppTheme.utilityCardSoftTint)

                Divider()
            }

            historyListView(items: transcriber.history)
        }
    }

    // MARK: - 电台直播字幕视图（宽松口播字幕 + 字幕历史）

    private func liveRadioContent(for item: PlaybackItem) -> some View {
        VStack(spacing: 0) {
            // 顶部电台标题 + 播放控制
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

                subtitleControlBar(for: item)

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

            liveSubtitleHistory
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // 固定在底部的当前口播字幕卡片（纯音乐时克制提示）
            liveSpeechDisplayCard
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
    }

    /// 字幕历史（仅展示语音识别口播字幕，默认正序从下往上滚动，支持切换倒序与复制全文）
    private var liveSubtitleHistory: some View {
        let items = subtitleSortNewestFirst
            ? Array(transcriber.history.reversed())
            : transcriber.history
        let sourceTag = transcriber.history.last?.sourceLabel

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(items.isEmpty ? "口播字幕记录" : "口播字幕 · 共 \(items.count) 条")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)

                if let sourceTag {
                    Text(sourceTag)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                }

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
                    Text("点击上方「开启字幕识别」后，识别到的主持人发言将按时间保存在这里。")
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    List(items) { entry in
                        HStack(alignment: .top, spacing: 12) {
                            Text(entry.timestampLabel)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                                .frame(minWidth: 54, alignment: .leading)

                            Text(verbatim: entry.text)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                        .contextMenu { sentenceMenu(text: entry.text, seekTime: nil) }
                        .id(entry.id)
                    }
                    .listStyle(.plain)
                    .onAppear {
                        if !subtitleSortNewestFirst, let lastID = items.last?.id {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                    // The count stays the same once the history is full.
                    .onChange(of: transcriber.history.last?.id) { _, lastID in
                        guard !subtitleSortNewestFirst, let lastID else { return }
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    private var liveSpeechDisplayCard: some View {
        let activeSpeech = player.isSubtitleLocked ? player.displayedCurrentLine : transcriber.currentSentence

        return VStack(alignment: .leading, spacing: 10) {
            if !transcriber.isActive {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.and.mic")
                        .foregroundStyle(.secondary)
                    Text("点击上方「开启字幕识别」，可在主持人发言时实时显示易读短句。")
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
                HStack(alignment: .top, spacing: 10) {
                    Text(verbatim: activeSpeech)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineSpacing(6)
                        .contextMenu { sentenceMenu(text: activeSpeech, seekTime: nil) }
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: activeSpeech)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    lockButton
                }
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
                        Text("已捕获口播，正在对齐播放延迟（\(Int(transcriber.liveDelaySeconds))s）…")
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

            Text("同步延迟：\(Int(transcriber.liveDelaySeconds))s")
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                transcriber.adjustLiveDelay(by: -2)
            } label: {
                Text("-2s")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
            }
            .buttonStyle(.plain)
            .disabled(transcriber.liveDelaySeconds <= 0)
            .help("字幕偏慢时点此提前 2 秒")

            Button {
                transcriber.adjustLiveDelay(by: 2)
            } label: {
                Text("+2s")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
            }
            .buttonStyle(.plain)
            .disabled(transcriber.liveDelaySeconds >= 25)
            .help("字幕抢跑偏快时点此延后 2 秒")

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

    // MARK: - 播客实时转写历史记录列表（长按任意一句复制或跳转回听）

    private func historyListView(items: [SubtitleHistoryItem]) -> some View {
        let sourceTag = items.last?.sourceLabel
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("字幕历史记录（长按可复制或回听）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let sourceTag {
                    Text(sourceTag)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                }
                Spacer()
                if !items.isEmpty {
                    Text("共 \(items.count) 条")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                copyAllButton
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
                    HStack(alignment: .top, spacing: 12) {
                        Text(entry.timestampLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(entry.seekTime != nil ? AppTheme.utilitySlate : AppTheme.textSecondary)
                            .padding(.top, 2)
                            .frame(minWidth: 52, alignment: .leading)

                        Text(verbatim: entry.text)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .contextMenu { sentenceMenu(text: entry.text, seekTime: entry.seekTime) }
                }
                .listStyle(.plain)
            }
        }
    }

    /// Live radio passes no seek time, because it cannot go back.
    @ViewBuilder
    private func sentenceMenu(text: String, seekTime: Double?) -> some View {
        Button {
            copySentence(text)
        } label: {
            Label("复制这句", systemImage: "doc.on.doc")
        }

        if let seekTime {
            Button {
                stopBrowsing()
                player.seek(to: seekTime)
            } label: {
                Label("从这里播放", systemImage: "play.fill")
            }
        }
    }

    private func scrollToActiveCue(_ proxy: ScrollViewProxy) {
        guard !player.isSubtitleLocked,
              let index = player.activeCueIndex,
              player.transcriptCues.indices.contains(index) else { return }
        let cueID = player.transcriptCues[index].id
        withAnimation(.easeInOut(duration: 0.45)) {
            proxy.scrollTo(cueID, anchor: .center)
        }
        // A long jump lands off center, because the list only guesses the height of lines it has not shown yet.
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            guard !isUserScrolling, !player.isSubtitleLocked, player.activeCueIndex == index else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(cueID, anchor: .center)
            }
        }
    }

    private func scheduleReturnToActiveCue(_ proxy: ScrollViewProxy) {
        returnToActiveCueTask?.cancel()
        returnToActiveCueTask = Task {
            try? await Task.sleep(for: Self.browseTimeout)
            guard !Task.isCancelled else { return }
            stopBrowsing()
            scrollToActiveCue(proxy)
        }
    }

    private func stopBrowsing() {
        returnToActiveCueTask?.cancel()
        returnToActiveCueTask = nil
        isUserScrolling = false
        centeredCueIndex = nil
    }

    private func openSpeechPrivacySettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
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

    private func copySentence(_ text: String) {
        writeToClipboard(text)
        withAnimation { isSentenceCopied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { isSentenceCopied = false }
        }
    }

    private func writeToClipboard(_ text: String) {
        UIPasteboard.general.string = text
    }
}

/// Distance from each visible cue to the middle of the list.
private struct CueDistanceKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]

    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}
