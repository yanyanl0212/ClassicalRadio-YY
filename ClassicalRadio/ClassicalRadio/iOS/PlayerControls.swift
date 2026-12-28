import SwiftUI
import AVFoundation
import AVKit

/// The buttons of the player page. Radio and podcasts share the positions:
/// list on the left, play in the middle, record or next episode on the right.
struct PlayerControls: View {
    let item: PlaybackItem

    @EnvironmentObject private var player: AudioPlayerManager
    // Observed because whether captions are on depends on it.
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @ObservedObject private var recorder = RadioRecorder.shared

    @State private var showingTracksSheet = false
    @State private var showingPodcastQueueSheet = false
    @State private var isExplainingRecognition = false

    var body: some View {
        VStack(spacing: 10) {
            mainRow
            secondaryRow
        }
        .sheet(isPresented: $showingTracksSheet) {
            LiveTracksView()
        }
        .sheet(isPresented: $showingPodcastQueueSheet) {
            PodcastQueueAndHistoryView()
        }
        .alert("录音", isPresented: Binding(
            get: { recorder.errorMessage != nil },
            set: { if !$0 { recorder.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(recorder.errorMessage ?? "")
        }
        .alert("听歌识曲还没开通", isPresented: $isExplainingRecognition) {
            Button("好", role: .cancel) {}
        } message: {
            Text("这个功能要用苹果的识曲服务，现在的版本还用不了。\n开通后，点一下就能听出正在放的是什么曲子。")
        }
    }

    private var mainRow: some View {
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

                    SleepTimerMenuButton(title: "定时")
                } else {
                    queueButton

                    Spacer()

                    nextEpisodeButton
                }
            }

            HStack(spacing: 14) {
                if !item.isLive {
                    SkipButton(seconds: -15)
                }
                PlayPauseButton(diameter: 64)
                if !item.isLive {
                    SkipButton(seconds: 15)
                }
            }
        }
    }

    private var secondaryRow: some View {
        HStack {
            captionsButton
                .frame(width: 60)

            Spacer()

            if item.isLive {
                recognizeButton
            } else {
                speedMenu
            }

            Spacer()

            if item.isLive {
                recordButton
                    .frame(width: 60, alignment: .trailing)
            } else {
                SleepTimerMenuButton()
                    .frame(width: 60, height: 44)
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

    private var recordButton: some View {
        let startedAt = recorder.startedAt

        return Button {
            if startedAt != nil {
                recorder.stop()
            } else {
                recorder.start(stationID: item.subscriptionID, stationName: item.title, url: item.url)
            }
        } label: {
            Group {
                if let startedAt {
                    Label {
                        Text(startedAt, style: .timer)
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "stop.circle.fill")
                    }
                    .foregroundStyle(AppTheme.liveBadge)
                } else {
                    Label("录音", systemImage: "record.circle")
                        .foregroundStyle(AppTheme.utilitySlate)
                        .opacity(player.isPlaying ? 1 : 0.35)
                }
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(AppTheme.utilitySoftBackground))
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(startedAt == nil && !player.isPlaying)
        .accessibilityLabel(startedAt == nil ? "录音" : "停止录音")
    }

    /// The only switch for captions. The block they show in opens the full page.
    private var captionsButton: some View {
        let isOn = player.captionsAreOn

        return Button {
            withAnimation(.easeInOut(duration: 0.22)) {
                player.toggleCaptions()
            }
        } label: {
            Text("字幕")
                .font(.caption.weight(.semibold))
                .foregroundStyle(isOn ? AppTheme.miniPlayerBackground : AppTheme.utilitySlate)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7).fill(isOn ? AppTheme.utilitySlate : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(AppTheme.utilitySlate, lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Gray while recognition is not enabled.
    private var recognizeButton: some View {
        Button {
            isExplainingRecognition = true
        } label: {
            Label("识曲", systemImage: "shazam.logo.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(MusicRecognizer.isAvailable ? AppTheme.utilitySlate : AppTheme.textSecondary.opacity(0.7))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
}

/// Where a podcast is, and the way to move within it.
struct PlaybackProgress: View {
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isDraggingSlider = false
    @State private var sliderValue: Double = 0

    var body: some View {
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
}

struct PlayPauseButton: View {
    let diameter: CGFloat

    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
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
                        .font(.system(size: diameter * 0.4))
                        .foregroundStyle(AppTheme.miniPlayerBackground)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }
}

/// Jumps back or ahead in a podcast.
struct SkipButton: View {
    let seconds: Int

    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        Button {
            player.skip(by: Double(seconds))
        } label: {
            Image(systemName: seconds < 0 ? "gobackward.\(-seconds)" : "goforward.\(seconds)")
                .font(.system(size: 22))
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(seconds < 0 ? "快退 \(-seconds) 秒" : "快进 \(seconds) 秒")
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
