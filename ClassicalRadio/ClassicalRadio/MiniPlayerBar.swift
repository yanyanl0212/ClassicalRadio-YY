import SwiftUI
import AVFoundation
import AVKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var showingSubtitleSheet = false
    @State private var isHoveringSubtitleToggle = false

    var body: some View {
        VStack(spacing: 0) {
            if let item = player.currentItem, !item.isLive {
                staticPodcastProgressBar
            } else {
                Rectangle()
                    .fill(AppTheme.borderSubtle)
                    .frame(height: 1)
            }

            if let item = player.currentItem {
                if shouldShowSubtitleCard(for: item) {
                    segmentedSubtitleCard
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
        #if os(iOS)
        .fullScreenCover(isPresented: $showingSubtitleSheet) {
            LiveSubtitleView()
        }
        #else
        .sheet(isPresented: $showingSubtitleSheet) {
            LiveSubtitleView()
        }
        #endif
    }

    private var subtitleStatusText: String {
        (transcriber.healthState.detailText ?? transcriber.healthState.badgeTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasDisplayableSubtitleText: Bool {
        !player.displayedCurrentLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !player.displayedPreviousLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func shouldShowSubtitleCard(for item: PlaybackItem) -> Bool {
        guard player.subtitlesEnabled else { return false }
        if item.isLive {
            // 电台小型字幕栏仅在开启口播字幕且确实有文字或状态文案时显示，避免出现空白条
            guard transcriber.isActive else { return false }
            return hasDisplayableSubtitleText || !subtitleStatusText.isEmpty
        }
        if hasDisplayableSubtitleText {
            return true
        }
        return transcriber.isActive && !subtitleStatusText.isEmpty
    }

    /// 极细静态播放进度线（播客模式顶部，height 2.5pt，不可拖动，无时间数字）
    private var staticPodcastProgressBar: some View {
        GeometryReader { proxy in
            let progress = player.duration > 0 ? min(max(player.currentTime / player.duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(AppTheme.borderSubtle.opacity(0.85))
                Rectangle()
                    .fill(AppTheme.utilitySlate)
                    .frame(width: proxy.size.width * progress)
            }
        }
        .frame(height: 2.5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 类似 Apple Music / 播客 App 的固定 2~3 行分段字幕卡片（100% 宽度留给文字，点击全屏打开详情）
    private var segmentedSubtitleCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            let previous = player.displayedPreviousLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let current = player.displayedCurrentLine.trimmingCharacters(in: .whitespacesAndNewlines)

            if !previous.isEmpty {
                Text(verbatim: previous)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary.opacity(0.8))
                    .lineLimit(1)
            }

            if !current.isEmpty {
                Text(verbatim: current)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: current)
            } else if transcriber.isActive && !subtitleStatusText.isEmpty {
                Text(subtitleStatusText)
                    .font(.caption)
                    .foregroundStyle(transcriber.healthState.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.utilityCardSoftTint)
        .contentShape(Rectangle())
        .onTapGesture {
            showingSubtitleSheet = true
        }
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
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if item.isLive {
                        liveBadge
                    }
                    Text(verbatim: item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                }

                if let error = player.errorMessage {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.destructive)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(player.errorDetail ?? error)
                } else if player.isBuffering {
                    Text("正在缓冲…")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                } else if item.isLive, let trackTitle = player.currentTrackTitle, !trackTitle.isEmpty {
                    // 独立直显电台实时曲目元数据，完全不受字幕开关、字幕锁定或字幕延迟队列影响
                    HStack(spacing: 4) {
                        Image(systemName: "music.note")
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.utilitySlate)
                        Text(verbatim: trackTitle)
                            .foregroundStyle(AppTheme.textPrimary.opacity(0.85))
                            .lineLimit(1)
                    }
                    .font(.caption2)
                } else {
                    Text(item.subtitle)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                showingSubtitleSheet = true
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                // 电台模式：心形收藏按钮始终占位显示在 CC 左侧，避免无曲目时按钮左右跳动
                if item.isLive {
                    let trackTitle = player.currentTrackTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let hasTrack = !trackTitle.isEmpty
                    let saved = hasTrack && favorites.isFavorited(rawTitle: trackTitle, stationName: item.title)
                    Button {
                        guard hasTrack else { return }
                        favorites.toggleFavorite(rawTitle: trackTitle, stationName: item.title)
                    } label: {
                        Image(systemName: saved ? "heart.fill" : "heart")
                            .font(.system(size: 16))
                            .foregroundStyle(saved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                            .opacity(hasTrack ? 1.0 : 0.3)
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasTrack)
                    .help(hasTrack ? (saved ? "已收藏当前曲目：\(trackTitle)（点击取消收藏）" : "收藏当前曲目：\(trackTitle)") : "当前电台暂无曲目信息")
                    .accessibilityLabel(hasTrack ? (saved ? "已收藏当前曲目" : "收藏当前曲目") : "当前电台暂无曲目信息")
                }

                // 显示/隐藏底部小型实时字幕栏
                let isSubtitleBarActive = shouldShowSubtitleCard(for: item)
                Button {
                    player.subtitlesEnabled.toggle()
                } label: {
                    Image(systemName: isSubtitleBarActive ? "captions.bubble.fill" : "captions.bubble")
                        .font(.system(size: 15.5))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(
                                isSubtitleBarActive
                                    ? AppTheme.utilityActiveBackground
                                    : (isHoveringSubtitleToggle ? AppTheme.utilitySoftBackground : Color.clear)
                            )
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringSubtitleToggle = $0 }
                .help(player.subtitlesEnabled ? "实时字幕：已开启（点击隐藏小型字幕栏）" : "实时字幕：已隐藏（点击显示小型字幕栏）")
                .accessibilityLabel("实时字幕")

                // 播放 / 暂停（缓冲时显示 ProgressView）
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

                // 播客模式：快进 15 秒
                if !item.isLive {
                    Button {
                        player.skip(by: 15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.system(size: 17))
                            .foregroundStyle(AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("快进 15 秒")
                }
            }
        }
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

#if os(iOS)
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
#elseif os(macOS)
struct AudioRoutePickerButton: NSViewRepresentable {
    let avPlayer: AVPlayer?

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.player = avPlayer
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(AppTheme.nsUtilitySlate, for: .normal)
        picker.setRoutePickerButtonColor(AppTheme.nsUtilityHover, for: .normalHighlighted)
        picker.setRoutePickerButtonColor(AppTheme.nsUtilityActive, for: .active)
        picker.setRoutePickerButtonColor(AppTheme.nsUtilityActive, for: .activeHighlighted)
        picker.toolTip = "音频投送（AirPlay / 切换音频输出设备）"
        picker.setAccessibilityLabel("音频投送")
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {
        if nsView.player !== avPlayer {
            nsView.player = avPlayer
        }
    }
}
#endif
