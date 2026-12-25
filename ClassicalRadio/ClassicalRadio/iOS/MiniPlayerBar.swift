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

    private static let podcastSpeedOptions: [Float] = [0.5, 0.8, 1.0, 1.25, 1.5]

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

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)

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
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if !player.displayedPreviousLine.isEmpty {
                    Text(verbatim: player.displayedPreviousLine)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.8))
                        .lineLimit(1)
                }

                if !player.displayedCurrentLine.isEmpty {
                    Text(verbatim: player.displayedCurrentLine)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: player.displayedCurrentLine)
                } else if player.isLoadingTranscript {
                    Text("正在加载字幕…")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                } else if player.hasTimedTranscript {
                    Text("开始说话后显示字幕")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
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
                showingSubtitleSheet = true
            }

            SubtitleLockButton()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.utilityCardSoftTint)
    }

    private var idleContent: some View {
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

    private func activePlayerContent(for item: PlaybackItem) -> some View {
        VStack(spacing: 8) {
            if item.isLive {
                VStack(spacing: 0) {
                    stationHeader(for: item)
                    ExpandingPanel(isExpanded: expandedLivePanel == .info) {
                        inlineStationInfoCard(for: item)
                    }
                    ExpandingPanel(isExpanded: expandedLivePanel == .track) {
                        nowPlayingCard(for: item)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        episodeHeader(for: item)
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

            if item.isLive {
                ZStack {
                    secondaryControls(for: item)
                    playPauseButton
                }
                .padding(.top, 4)
            } else {
                podcastPlaybackControls
                secondaryControls(for: item)
            }
        }
    }

    private var podcastPlaybackControls: some View {
        let nextEpisode = player.podcastQueue.first

        return HStack(spacing: 0) {
            speedMenu

            Spacer()

            Button {
                player.skip(by: -15)
            } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 22))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("快退 15 秒")

            Spacer()

            playPauseButton

            Spacer()

            Button {
                player.skip(by: 15)
            } label: {
                Image(systemName: "goforward.15")
                    .font(.system(size: 22))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("快进 15 秒")

            Spacer()

            Button {
                _ = player.playNextInQueue()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .opacity(nextEpisode == nil ? 0.35 : 1)
                    .frame(width: 52, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(nextEpisode == nil)
            .accessibilityLabel("播放下一集")
        }
    }

    /// 字幕、播放列表、投屏
    private func secondaryControls(for item: PlaybackItem) -> some View {
        HStack {
            subtitleButton(for: item)

            Spacer()

            if !item.isLive {
                PodcastQueueToolbarButton {
                    showingPodcastQueueSheet = true
                }
                .padding(.trailing, 8)
            }

            // 系统音频投送（AirPlay / 音频输出设备选择，统一深海蓝灰 #2B3A55）
            AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                .frame(width: 24, height: 24)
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
                .frame(width: 52, height: 44)
                .contentShape(Rectangle())
        }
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

    private func stationHeader(for item: PlaybackItem) -> some View {
        let isInfoOpen = expandedLivePanel == .info
        let isTrackOpen = expandedLivePanel == .track

        return HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    expandedLivePanel = isInfoOpen ? nil : .info
                }
            } label: {
                HStack(spacing: 6) {
                    liveBadge
                    Text(verbatim: item.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isInfoOpen ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(AppTheme.textSecondary)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("展开或收起电台简介")

            recordButton(for: item)

            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    expandedLivePanel = isTrackOpen ? nil : .track
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                    Text("曲目")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(isTrackOpen ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                )
                .foregroundStyle(isTrackOpen ? AppTheme.surfaceBackground : AppTheme.utilitySlate)
                // Keeps the label on the button while the bar grows.
                .geometryGroup()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("曲目")
        }
    }

    private func recordButton(for item: PlaybackItem) -> some View {
        let isRecording = recorder.startedAt != nil

        return Button {
            if isRecording {
                recorder.stop()
            } else {
                recorder.start(stationID: item.subscriptionID, stationName: item.title, url: item.url)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isRecording ? "stop.fill" : "record.circle")
                    .font(.system(size: 11, weight: .semibold))
                if let startedAt = recorder.startedAt {
                    Text(startedAt, style: .timer)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                } else {
                    Text("录音")
                        .font(.caption2.weight(.semibold))
                }
            }
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(isRecording ? AppTheme.liveBadge : AppTheme.utilitySoftBackground))
            .foregroundStyle(isRecording ? Color.white : AppTheme.utilitySlate)
        }
        .buttonStyle(.plain)
        .disabled(!isRecording && !player.isPlaying)
        .accessibilityLabel(isRecording ? "停止录音" : "录音")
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

    @ViewBuilder
    private func nowPlayingCard(for item: PlaybackItem) -> some View {
        if let error = player.errorMessage {
            nowPlayingRow(title: "播放出错", detail: error, isTrack: false)
        } else if player.isBuffering {
            nowPlayingRow(title: "正在缓冲…", detail: nil, isTrack: false)
        } else if let rawTitle = player.currentTrackTitle,
                  case let track = TrackTitleParts(rawTitle),
                  // Between tracks, some stations send their own name and website.
                  track.artist != item.title {
            HStack(spacing: 0) {
                Button {
                    showingTracksSheet = true
                } label: {
                    nowPlayingRow(title: track.title, detail: track.artist, isTrack: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("曲目")

                let isSaved = favorites.isFavorited(rawTitle: rawTitle, stationName: item.title)
                heartButton(isSaved: isSaved, label: isSaved ? "已收藏当前曲目" : "收藏当前曲目") {
                    favorites.toggleFavorite(rawTitle: rawTitle, stationName: item.title)
                }
                .padding(.trailing, 6)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.utilitySoftBackground))
        } else {
            nowPlayingRow(title: "正在直播", detail: "这个电台暂时没有提供曲名", isTrack: false)
        }
    }

    private func nowPlayingRow(title: String, detail: String?, isTrack: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.miniPlayerBackground)
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isTrack ? AppTheme.utilitySlate : AppTheme.textSecondary.opacity(0.6))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(isTrack ? .headline : .subheadline.weight(.semibold))
                    .foregroundStyle(isTrack ? AppTheme.textPrimary : AppTheme.textSecondary)
                if let detail {
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isTrack ? Color.clear : AppTheme.neutralChipBackground.opacity(0.55))
        )
        .contentShape(Rectangle())
    }

    private func heartButton(isSaved: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .font(.system(size: 20))
                .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                .frame(width: 44, height: 44)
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
