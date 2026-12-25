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

    @State private var isDraggingSlider = false
    @State private var sliderValue: Double = 0
    @State private var showingSubtitleSheet = false
    @State private var showingTracksSheet = false
    @State private var episodeNotes: EpisodeNotesPayload?
    @State private var isHoveringSubtitleToggle = false

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)

            if let item = player.currentItem {
                if player.subtitlesEnabled && shouldShowSubtitleCard(for: item) {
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
        .sheet(isPresented: $showingSubtitleSheet) {
            LiveSubtitleView()
        }
        .sheet(isPresented: $showingTracksSheet) {
            LiveTracksView()
        }
        .sheet(item: $episodeNotes) { payload in
            EpisodeNotesSheetView(payload: payload)
        }
    }

    private func shouldShowSubtitleCard(for item: PlaybackItem) -> Bool {
        if item.isLive {
            // 电台小型字幕栏仅在开启口播字幕时显示，不再重复展示下方播放栏已有的曲目信息
            return transcriber.isActive
        }
        return player.hasTimedTranscript || transcriber.isActive || !player.displayedCurrentLine.isEmpty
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
                } else if transcriber.isActive {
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

            // 仅保留锁定当前句按钮（小型字幕框统一使用共通深海蓝灰 #2B3A55）
            Button {
                player.isSubtitleLocked.toggle()
            } label: {
                Image(systemName: player.isSubtitleLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(player.isSubtitleLocked ? AppTheme.utilityActiveBackground : AppTheme.utilitySoftBackground))
            }
            .buttonStyle(.plain)
            .help(player.isSubtitleLocked ? "已锁定当前句，点击恢复更新" : "锁定当前句方便阅读核对")
            .accessibilityLabel(player.isSubtitleLocked ? "解除锁定字幕" : "锁定当前句")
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
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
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
                    } else if player.isSubtitleLocked && player.subtitlesEnabled {
                        Text("字幕已锁定 · 暂停更新")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.utilitySlateSecondary)
                    } else {
                        Text(item.subtitle)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    if item.isLive {
                        showingTracksSheet = true
                    } else {
                        episodeNotes = EpisodeNotesPayload.from(playbackItem: item)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(item.isLive ? "曲目" : "单集介绍")

                // 电台收藏当前曲目（未收藏为深海蓝灰 #2B3A55，点击收藏后变为柔和心形语义红 #E05A5A）
                if item.isLive, let trackTitle = player.currentTrackTitle, !trackTitle.isEmpty {
                    let saved = favorites.isFavorited(rawTitle: trackTitle, stationName: item.title)
                    Button {
                        favorites.toggleFavorite(rawTitle: trackTitle, stationName: item.title)
                    } label: {
                        Image(systemName: saved ? "heart.fill" : "heart")
                            .font(.system(size: 16))
                            .foregroundStyle(saved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(saved ? "已收藏当前曲目：\(trackTitle)（点击取消收藏）" : "收藏当前曲目：\(trackTitle)")
                    .accessibilityLabel(saved ? "已收藏当前曲目" : "收藏当前曲目")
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

            ZStack {
                HStack {
                    // 打开字幕窗口（小型字幕栏显示时呈柔和高亮）
                    let isSubtitleBarActive = player.subtitlesEnabled && shouldShowSubtitleCard(for: item)
                    Button {
                        showingSubtitleSheet = true
                    } label: {
                        Text("字幕")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 7).fill(
                                    isSubtitleBarActive
                                        ? AppTheme.utilityActiveBackground
                                        : (isHoveringSubtitleToggle ? AppTheme.utilitySoftBackground : Color.clear)
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7).stroke(AppTheme.utilitySlate, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { isHoveringSubtitleToggle = $0 }
                    .help("打开字幕")
                    .accessibilityLabel("实时字幕")

                    Spacer()

                    // 系统音频投送（AirPlay / 音频输出设备选择，统一深海蓝灰 #2B3A55）
                    AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                        .frame(width: 24, height: 24)
                }

                HStack(spacing: 14) {
                    if !item.isLive {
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
                    }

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

                    if !item.isLive {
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
                    }
                }
            }
            .padding(.top, 4)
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
