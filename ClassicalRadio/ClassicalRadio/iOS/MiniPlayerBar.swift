import SwiftUI
import AVFoundation
import AVKit
import UIKit

struct MiniPlayerBar: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared
    @ObservedObject private var recorder = RadioRecorder.shared

    /// The kind of subscription the page behind the bar lists. Nil when it lists none.
    var page: SourceType?
    /// Opens the saved tracks page.
    var onShowFavoriteTracks: () -> Void = {}

    private enum ExpandedLivePanel {
        case track
        case info
    }

    @State private var isDraggingSlider = false
    @State private var sliderValue: Double = 0
    @State private var showingSubtitleSheet = false
    @State private var showingTracksSheet = false
    @State private var showingPodcastQueueSheet = false
    @State private var isEpisodeNotesExpanded = false
    @State private var expandedLivePanel: ExpandedLivePanel?
    @State private var isAddressCopied = false
    @State private var isHoveringSubtitleToggle = false
    @State private var isShowingSavedHint = false
    @State private var isExplainingRecognition = false
    @State private var isSwitchBackCollapsed = false
    @State private var savedHintTimer: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)

            if isShowingSavedHint {
                savedHint
            }

            // Offered on the page of the kind that is not playing: that is where the listener looks for it.
            if let target = known(player.switchBackTarget), page == target.sourceType {
                if isSwitchBackCollapsed {
                    switchBackHandle
                } else {
                    switchBackStrip(to: target)
                }
            }

            if let item = player.currentItem {
                if isShowingSubtitleCard(for: item) {
                    segmentedSubtitleCard(for: item)
                    Rectangle()
                        .fill(AppTheme.borderSubtle.opacity(0.75))
                        .frame(height: 1)
                }

                activePlayerContent(for: item)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            } else {
                idleContent
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .background(AppTheme.miniPlayerBackground)
        .onChange(of: player.currentItem) { _, item in
            expandedLivePanel = nil
            isEpisodeNotesExpanded = false
            isAddressCopied = false
            if let item {
                transcriber.selectedLanguage = store.speechLanguage(for: item.subscriptionID)
            }
        }
        .sheet(isPresented: $showingSubtitleSheet) {
            LiveSubtitleView()
        }
        .sheet(isPresented: $showingTracksSheet) {
            LiveTracksView()
        }
        .alert("录音", isPresented: Binding(
            get: { recorder.errorMessage != nil },
            set: { if !$0 { recorder.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(recorder.errorMessage ?? "")
        }
        .sheet(isPresented: $showingPodcastQueueSheet) {
            PodcastQueueAndHistoryView()
        }
        .alert("听歌识曲还没开通", isPresented: $isExplainingRecognition) {
            Button("好", role: .cancel) {}
        } message: {
            Text("这个功能要用苹果的识曲服务，现在的版本还用不了。\n开通后，点一下就能听出正在放的是什么曲子。")
        }
    }

    private func shouldShowSubtitleCard(for item: PlaybackItem) -> Bool {
        // A failed start leaves the transcriber inactive, and the card must still show why.
        if transcriber.isActive || transcriber.healthState.canRetry {
            return true
        }
        return !item.isLive && (player.hasTimedTranscript || player.isLoadingTranscript)
    }

    private func isShowingSubtitleCard(for item: PlaybackItem) -> Bool {
        player.subtitlesEnabled && shouldShowSubtitleCard(for: item)
    }

    /// Turns subtitles on or off. Recognition only runs for items without their own transcript.
    private func toggleSubtitles(for item: PlaybackItem) {
        if isShowingSubtitleCard(for: item) {
            player.subtitlesEnabled = false
            player.isSubtitleLocked = false
            transcriber.stop()
            return
        }
        player.subtitlesEnabled = true
        if !shouldShowSubtitleCard(for: item) {
            transcriber.toggle(for: item.url, isLive: item.isLive)
        }
    }

    /// 类似 Apple Music / 播客 App 的固定 2~3 行分段字幕卡片（无快速横向滚动）
    private func segmentedSubtitleCard(for item: PlaybackItem) -> some View {
        // The line being spoken gets the full width. What is secondary shares the row above it.
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                subtitleCardTopLine
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Shown where the speech is recognized, so a wrong language is easy to spot.
                if item.isLive || !(player.hasTimedTranscript || player.isLoadingTranscript) {
                    languageMenu(for: item)
                }

                SubtitleLockButton()
            }

            if !player.displayedCurrentLine.isEmpty {
                Text(verbatim: player.displayedCurrentLine)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: player.displayedCurrentLine)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            showingSubtitleSheet = true
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.utilityCardSoftTint)
    }

    /// The line before the current one, or what the card is waiting for.
    @ViewBuilder
    private var subtitleCardTopLine: some View {
        if !player.displayedCurrentLine.isEmpty {
            Text(verbatim: player.displayedPreviousLine)
                .foregroundStyle(AppTheme.textSecondary.opacity(0.8))
                .lineLimit(1)
        } else if player.isLoadingTranscript {
            Text("正在加载字幕…")
                .foregroundStyle(AppTheme.textSecondary)
        } else if player.hasTimedTranscript || transcriber.healthState.isListening {
            HStack(spacing: 5) {
                Text("正在听")
                ListeningDots()
            }
            .foregroundStyle(AppTheme.textSecondary)
        } else {
            Text(transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
                .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                .lineLimit(2)
        }
    }

    /// Tells where a saved track went. Without it, the way to Apple Music is hard to find.
    private var savedHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "heart.fill")
                .foregroundStyle(AppTheme.favoriteRed)
            Text("已收藏，在「我的 - 收藏曲目」里可以看到")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button("去看看") {
                savedHintTimer?.cancel()
                isShowingSavedHint = false
                onShowFavoriteTracks()
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)
        }
        .font(.caption)
        .foregroundStyle(AppTheme.surfaceBackground)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.utilitySlate)
        .transition(.opacity)
    }

    private func showSavedHint() {
        savedHintTimer?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            isShowingSavedHint = true
        }
        savedHintTimer = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                isShowingSavedHint = false
            }
        }
    }

    private func languageMenu(for item: PlaybackItem) -> some View {
        Menu {
            Picker("主持人说什么语言", selection: Binding(
                get: { transcriber.selectedLanguage },
                set: { language in
                    store.setSpeechLanguage(language, for: item.subscriptionID)
                    transcriber.selectedLanguage = language
                    transcriber.restartIfActive(url: item.url, isLive: item.isLive)
                }
            )) {
                ForEach(SpeechLanguage.allCases) { language in
                    Text(language.label).tag(language)
                }
            }
        } label: {
            HStack(spacing: 2) {
                Text(transcriber.selectedLanguage.shortLabel)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
            .font(.caption2.weight(.medium))
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(AppTheme.surfaceBackground))
            .foregroundStyle(AppTheme.utilitySlate)
        }
        .accessibilityLabel("字幕语言")
    }

    @ViewBuilder
    private var idleContent: some View {
        if let target = known(player.lastListened) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("上次在听")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(verbatim: title(of: target))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: detail(of: target))
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // With nothing playing, this is the only way to the queue.
                if !player.podcastQueue.isEmpty {
                    Button {
                        showingPodcastQueueSheet = true
                    } label: {
                        Image(systemName: "list.number")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放列表")
                }

                Button(actionTitle(of: target)) {
                    player.resume(target)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.surfaceBackground)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(AppTheme.utilitySlate))
                .buttonStyle(.plain)
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "music.note")
                    .foregroundStyle(AppTheme.utilitySlate)
                Text("选择电台或播客单集开始收听")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
            }
            .frame(height: 36)
        }
    }

    /// The way back after a change between radio and podcast. It stays until used or dismissed:
    /// gone on its own, the thing heard before would be hard to find again.
    private func switchBackStrip(to target: ResumeTarget) -> some View {
        HStack(spacing: 8) {
            (Text("上次在听 ") + Text(verbatim: title(of: target)).fontWeight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(actionTitle(of: target)) {
                player.resume(target)
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isSwitchBackCollapsed = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.7)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起")
        }
        .font(.caption)
        .foregroundStyle(AppTheme.surfaceBackground)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .background(AppTheme.utilitySlate)
    }

    /// The strip put away: a tab on the left edge, floating over the list just above the bar.
    private var switchBackHandle: some View {
        let shape = UnevenRoundedRectangle(bottomTrailingRadius: 12, topTrailingRadius: 12, style: .continuous)
        return Color.clear
            .frame(height: 0)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomLeading) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isSwitchBackCollapsed = false
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 22, height: 48)
                        .background(shape.fill(.regularMaterial))
                        .overlay(shape.strokeBorder(AppTheme.borderSubtle, lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上次在听")
                .padding(.bottom, 8)
            }
    }

    /// Nil for a station the user has since removed.
    private func known(_ target: ResumeTarget?) -> ResumeTarget? {
        if case .radio(let station) = target {
            return store.subscription(id: station.id).map(ResumeTarget.radio)
        }
        return target
    }

    private func title(of target: ResumeTarget) -> String {
        switch target {
        case .radio(let station): return station.name
        case .podcast(let entry): return entry.episode.title
        }
    }

    private func detail(of target: ResumeTarget) -> String {
        switch target {
        case .radio:
            return "电台"
        case .podcast(let entry):
            if entry.completed {
                return "\(entry.podcastName) · 已听完"
            }
            if let position = entry.resumePosition {
                return "\(entry.podcastName) · 停在 \(AudioPlayerManager.formatTime(position))"
            }
            return entry.podcastName
        }
    }

    private func actionTitle(of target: ResumeTarget) -> String {
        switch target {
        case .radio: return "回到直播"
        case .podcast: return "接着听"
        }
    }

    private func activePlayerContent(for item: PlaybackItem) -> some View {
        VStack(spacing: 8) {
            if item.isLive {
                VStack(spacing: 0) {
                    stationHeader(for: item)
                    ExpandingPanel(isExpanded: expandedLivePanel == .info) {
                        inlineStationInfoCard(for: item)
                    }
                    if let track = currentTrack(for: item) {
                        ExpandingPanel(isExpanded: expandedLivePanel == .track) {
                            InlineTrackCard(rawTitle: track, isShown: expandedLivePanel == .track)
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        episodeHeader(for: item)
                        speedMenu
                        episodeHeartButton(for: item)
                    }
                    if item.episodeID != nil {
                        ExpandingPanel(isExpanded: isEpisodeNotesExpanded) {
                            InlineEpisodeNotesCard(item: item)
                        }
                    }
                }
            }

            if !item.isLive {
                VStack(spacing: 2) {
                    Slider(
                        value: Binding(
                            get: { isDraggingSlider ? sliderValue : player.currentTime },
                            set: { newValue in
                                sliderValue = newValue
                                isDraggingSlider = true
                            }
                        ),
                        in: 0...max(player.duration, 1),
                        onEditingChanged: { editing in
                            if !editing {
                                player.seek(to: sliderValue)
                                isDraggingSlider = false
                            }
                        }
                    )
                    .controlSize(.small)
                    .tint(AppTheme.utilitySlate)

                    HStack {
                        Text(AudioPlayerManager.formatTime(isDraggingSlider ? sliderValue : player.currentTime))
                        Spacer()
                        Text(AudioPlayerManager.formatTime(player.duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AppTheme.textSecondary)
                }
            }

            playbackControls(for: item)
            secondaryControls(for: item)
        }
    }

    /// 电台与播客同一套位置：左边列表，中间播放，右边录音或下一集
    private func playbackControls(for item: PlaybackItem) -> some View {
        ZStack {
            HStack {
                if item.isLive {
                    Button {
                        showingTracksSheet = true
                    } label: {
                        controlLabel("曲目列表") {
                            Image(systemName: "list.number")
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    recordButton(for: item)
                } else {
                    queueButton

                    Spacer()

                    nextEpisodeButton
                }
            }

            HStack(spacing: 14) {
                if !item.isLive {
                    skipButton(by: -15, systemImage: "gobackward.15", label: "快退 15 秒")
                }
                playPauseButton
                if !item.isLive {
                    skipButton(by: 15, systemImage: "goforward.15", label: "快进 15 秒")
                }
            }
        }
    }

    private func controlLabel(_ title: String, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 3) {
            icon()
                .font(.system(size: 19, weight: .medium))
                .frame(height: 24)
            Text(title)
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(AppTheme.utilitySlate)
        .frame(width: 60, height: 50)
        .contentShape(Rectangle())
    }

    private var queueButton: some View {
        let count = player.podcastQueue.count

        return Button {
            showingPodcastQueueSheet = true
        } label: {
            controlLabel("播放列表") {
                Image(systemName: "list.number")
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AppTheme.miniPlayerBackground)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 15, minHeight: 15)
                                .background(Capsule().fill(AppTheme.utilitySlate))
                                .fixedSize()
                                .offset(x: 11, y: -6)
                        }
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "播放列表，\(count) 集" : "播放列表")
    }

    private var nextEpisodeButton: some View {
        let hasNext = !player.podcastQueue.isEmpty

        return Button {
            _ = player.playNextInQueue()
        } label: {
            controlLabel("下一集") {
                Image(systemName: "forward.end.fill")
            }
            .opacity(hasNext ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!hasNext)
    }

    private func skipButton(by seconds: Double, systemImage: String, label: String) -> some View {
        Button {
            player.skip(by: seconds)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 22))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// 字幕、投屏，电台与播客一样
    private func secondaryControls(for item: PlaybackItem) -> some View {
        HStack {
            subtitleButton(for: item)
                .frame(width: 60)

            Spacer()

            // 系统音频投送（AirPlay / 音频输出设备选择，统一深海蓝灰 #2B3A55）
            AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                .frame(width: 24, height: 24)
                .frame(width: 60)
        }
    }

    /// 开关小型字幕框；点字幕框打开完整字幕页
    private func subtitleButton(for item: PlaybackItem) -> some View {
        let isSubtitleBarActive = isShowingSubtitleCard(for: item)

        return Button {
            toggleSubtitles(for: item)
        } label: {
            Text("字幕")
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSubtitleBarActive ? AppTheme.miniPlayerBackground : AppTheme.utilitySlate)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7).fill(
                        isSubtitleBarActive
                            ? AppTheme.utilitySlate
                            : (isHoveringSubtitleToggle ? AppTheme.utilitySoftBackground : Color.clear)
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7).stroke(AppTheme.utilitySlate, lineWidth: 1)
                )
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHoveringSubtitleToggle = $0 }
        .accessibilityLabel("字幕")
        .accessibilityAddTraits(isSubtitleBarActive ? .isSelected : [])
    }

    private var playPauseButton: some View {
        Button {
            player.togglePlayPause()
        } label: {
            ZStack {
                Circle().fill(AppTheme.utilitySlate)
                if player.isBuffering && player.isPlaying {
                    ProgressView()
                        .controlSize(.small)
                        .tint(AppTheme.miniPlayerBackground)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(AppTheme.miniPlayerBackground)
                }
            }
            .frame(width: 54, height: 54)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }

    /// A tap steps to the next common speed. A long press lists every speed.
    private var speedMenu: some View {
        let isNormal = abs(player.playbackRate - 1.0) < 0.01

        return Menu {
            ForEach(PlaybackSpeed.all, id: \.self) { rate in
                Button {
                    player.setPlaybackRate(rate)
                } label: {
                    HStack {
                        Text(PlaybackSpeed.text(rate))
                        if abs(player.playbackRate - rate) < 0.01 {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Text(PlaybackSpeed.text(player.playbackRate))
                .font(.caption.weight(.semibold))
                .foregroundStyle(isNormal ? AppTheme.utilitySlate : AppTheme.warningAmber)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        } primaryAction: {
            player.setPlaybackRate(PlaybackSpeed.next(after: player.playbackRate))
        }
        .accessibilityLabel("播放倍速")
    }

    private func stationHeader(for item: PlaybackItem) -> some View {
        let isInfoOpen = expandedLivePanel == .info

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    expandedLivePanel = isInfoOpen ? nil : .info
                }
            } label: {
                HStack(spacing: 6) {
                    liveBadge
                    Text(verbatim: item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .rotationEffect(.degrees(isInfoOpen ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("展开或收起电台简介")

            // The heart saves the track, so it sits on the track's line.
            HStack(spacing: 0) {
                trackLine(for: item)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let track = currentTrack(for: item) {
                    let isSaved = favorites.isFavorited(rawTitle: track, stationName: item.title)
                    heartButton(isSaved: isSaved, label: isSaved ? "取消收藏当前曲目" : "收藏当前曲目") {
                        if favorites.toggleFavorite(rawTitle: track, stationName: item.title) {
                            showSavedHint()
                        }
                    }
                    // Easier to hit than the line is tall.
                    .padding(.vertical, -7)
                } else if player.errorMessage == nil, !player.isBuffering {
                    recognizeButton
                }
            }
            .frame(minHeight: 30)
        }
    }

    /// Shown where a station names no track. Gray while recognition is not enabled.
    private var recognizeButton: some View {
        Button {
            isExplainingRecognition = true
        } label: {
            Label("识曲", systemImage: "shazam.logo.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(MusicRecognizer.isAvailable ? AppTheme.utilitySlate : AppTheme.textSecondary.opacity(0.7))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                .fixedSize()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func trackLine(for item: PlaybackItem) -> some View {
        if let error = player.errorMessage {
            Text(error)
                .font(.caption)
                .foregroundStyle(AppTheme.destructive)
                .lineLimit(2)
        } else if let rawTitle = currentTrack(for: item) {
            let track = TrackTitleParts(rawTitle)
            let isOpen = expandedLivePanel == .track
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    expandedLivePanel = isOpen ? nil : .track
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                    Text(verbatim: [track.title, track.artist].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(AppTheme.textSecondary)
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("展开或收起曲目详情")
        } else {
            Text(player.isBuffering ? "正在缓冲…" : "正在直播 · 暂时没有曲目信息")
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .frame(minHeight: 24)
        }
    }

    private func currentTrack(for item: PlaybackItem) -> String? {
        // Between tracks, some stations send their own name and website.
        guard let rawTitle = player.currentTrackTitle, TrackTitleParts(rawTitle).artist != item.title else { return nil }
        return rawTitle
    }

    private func recordButton(for item: PlaybackItem) -> some View {
        Button {
            if recorder.startedAt != nil {
                recorder.stop()
            } else {
                recorder.start(stationID: item.subscriptionID, stationName: item.title, url: item.url)
            }
        } label: {
            if let startedAt = recorder.startedAt {
                VStack(spacing: 3) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 22, weight: .medium))
                        .frame(height: 24)
                    Text(startedAt, style: .timer)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(AppTheme.liveBadge)
                .frame(width: 60, height: 50)
                .contentShape(Rectangle())
            } else {
                controlLabel("录音") {
                    Image(systemName: "record.circle")
                }
                .opacity(player.isPlaying ? 1 : 0.35)
            }
        }
        .buttonStyle(.plain)
        .disabled(recorder.startedAt == nil && !player.isPlaying)
        .accessibilityLabel(recorder.startedAt == nil ? "录音" : "停止录音")
    }

    private func inlineStationInfoCard(for item: PlaybackItem) -> some View {
        let station = store.subscription(id: item.subscriptionID)
            ?? Subscription(name: item.title, urlString: item.url.absoluteString, type: .radio)
        let info = StationCatalog.info(for: station.urlString)
        let lang = store.speechLanguage(for: station.id).label
        let trackFlag: String? = info?.sendsTrackTitles.map { $0 ? "有曲目" : "无曲目" }
        let meta = [lang, trackFlag, station.hostDisplay].compactMap { $0 }.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 6) {
            Text(info?.summary ?? "这是你自己添加的电台，暂时没有介绍。")
                .font(.caption)
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(verbatim: meta)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    UIPasteboard.general.string = station.urlString
                    isAddressCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        isAddressCopied = false
                    }
                } label: {
                    Label(isAddressCopied ? "已复制" : "复制地址", systemImage: isAddressCopied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isAddressCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.utilitySoftBackground)
        )
    }

    private func heartButton(isSaved: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .font(.system(size: 20))
                .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                // As wide as the buttons below it, so they line up.
                .frame(width: 60, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func episodeHeader(for item: PlaybackItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(verbatim: item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                if item.episodeID != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .rotationEffect(.degrees(isEpisodeNotesExpanded ? 90 : 0))
                }
            }

            if let error = player.errorMessage {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.destructive)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(episodeStatus(for: item))
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.22)) {
                isEpisodeNotesExpanded.toggle()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("展开或收起单集介绍")
    }

    @ViewBuilder
    private func episodeHeartButton(for item: PlaybackItem) -> some View {
        if case .episode(let subscriptionID, let podcastName, let episode) = item {
            let isSaved = favoriteEpisodes.isFavorited(subscriptionID: subscriptionID, episodeID: episode.id)
            heartButton(isSaved: isSaved, label: isSaved ? "取消收藏单集" : "收藏单集") {
                favoriteEpisodes.toggleFavorite(
                    subscriptionID: subscriptionID,
                    podcastName: podcastName,
                    episode: episode
                )
            }
        }
    }

    private func episodeStatus(for item: PlaybackItem) -> String {
        if player.isBuffering {
            return "正在缓冲…"
        }
        return item.subtitle
    }

    private var liveBadge: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(Color.white)
                .frame(width: 5, height: 5)
            Text("LIVE")
                .font(.system(size: 9, weight: .bold))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(AppTheme.liveBadge))
        .foregroundStyle(.white)
    }
}

// MARK: - 跨平台原生音频投送按钮（iOS / macOS 接入 AVKit.AVRoutePickerView）

struct AudioRoutePickerButton: UIViewRepresentable {
    let avPlayer: AVPlayer?

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.tintColor = AppTheme.uiUtilitySlate
        picker.activeTintColor = AppTheme.uiUtilityActive
        picker.accessibilityLabel = "音频投送"
        picker.accessibilityHint = "选择 AirPlay、蓝牙耳机或外接扬声器播放音频"
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.prioritizesVideoDevices = false
    }
}

/// 原地展开的曲目详情：全名、复制、去 Apple Music
/// Three dots lit in turn: the app is listening and has not stopped.
private struct ListeningDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let lit = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .frame(width: 4, height: 4)
                        .opacity(index == lit ? 1 : 0.25)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct InlineTrackCard: View {
    let rawTitle: String
    /// The card stays in the view tree while closed, and must not search then.
    let isShown: Bool

    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @State private var isCopied = false
    /// Set when the search ran without an answer worth keeping, such as with no network.
    @State private var unkeptLookup: AppleMusicLookup?

    private var lookup: AppleMusicLookup? {
        favorites.appleMusicLookup(for: rawTitle) ?? unkeptLookup
    }

    var body: some View {
        let track = TrackTitleParts(rawTitle)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    if let artist = track.artist {
                        Text(verbatim: artist)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                // Apple Music does not find every track. The name is then needed for a search by hand.
                Button(action: copy) {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCopied ? "已复制" : "复制曲名")
            }

            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)

            appleMusicRow
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.utilitySoftBackground))
        .task(id: "\(isShown)|\(rawTitle)") {
            unkeptLookup = nil
            guard isShown else { return }
            unkeptLookup = await favorites.lookUpInAppleMusic(rawTitle: rawTitle)
        }
    }

    /// Says what Apple Music has before the user leaves for it.
    @ViewBuilder
    private var appleMusicRow: some View {
        if let lookup {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    switch lookup.level {
                    case .exactTrack:
                        Label("Apple Music 里找到了", systemImage: "checkmark")
                            .foregroundStyle(AppTheme.statusPositive)
                    case .approximateVersion:
                        Label("找到的版本可能不同", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warningAmber)
                    case .searchFallback:
                        Text("Apple Music 里没找到")
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Spacer(minLength: 4)

                    Button {
                        if let url = lookup.url {
                            openURL(url)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if lookup.level == .searchFallback {
                                Image(systemName: "magnifyingglass")
                                Text("去搜")
                            } else {
                                AppleMusicBadge(size: 15)
                                Text("去看")
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppTheme.surfaceBackground))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(lookup.level == .searchFallback ? "去 Apple Music 搜" : "去 Apple Music 看")
                }

                // Only a doubtful match needs its name: the user decides from it whether to go.
                if lookup.level == .approximateVersion, let matched = lookup.matchedTitle {
                    Text(verbatim: matched)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            .font(.caption)
        } else {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在 Apple Music 里找…")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .frame(minHeight: 27)
        }
    }

    private func copy() {
        UIPasteboard.general.string = rawTitle
        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            isCopied = false
        }
    }
}

/// Opens in place by growing in height. The content stays in the view tree, so it does not slide in.
private struct ExpandingPanel<Content: View>: View {
    let isExpanded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.top, 8)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: isExpanded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(isExpanded ? 1 : 0)
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
    }
}

/// A separate view, so the notes are not parsed again each time the playback time changes.
private struct InlineEpisodeNotesCard: View {
    let item: PlaybackItem

    @State private var isNotesCopied = false

    var body: some View {
        let payload = EpisodeNotesPayload.from(playbackItem: item)

        return VStack(alignment: .leading, spacing: 6) {
            if let payload, payload.hasNotes {
                ScrollView {
                    Text(payload.attributedNotes)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 160)

                HStack {
                    if !payload.metadataLine.isEmpty {
                        Text(verbatim: payload.metadataLine)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        UIPasteboard.general.string = payload.copyableText
                        isNotesCopied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            isNotesCopied = false
                        }
                    } label: {
                        Label(isNotesCopied ? "已复制" : "复制介绍", systemImage: isNotesCopied ? "checkmark" : "doc.on.doc")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(isNotesCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("暂无单集介绍")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.utilitySoftBackground)
        )
    }
}

/// 锁定当前句，小字幕框和完整字幕页共用
struct SubtitleLockButton: View {
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        let isLocked = player.isSubtitleLocked

        Button {
            player.isSubtitleLocked.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 12))
                if isLocked {
                    Text("已锁定")
                        .font(.caption.weight(.semibold))
                }
            }
            .fixedSize()
            .padding(.horizontal, isLocked ? 10 : 0)
            .frame(minWidth: 28, minHeight: 28)
            .background(Capsule().fill(isLocked ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground))
            .foregroundStyle(isLocked ? AppTheme.surfaceBackground : AppTheme.utilitySlate)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isLocked ? "解除锁定字幕" : "锁定当前句")
    }
}
