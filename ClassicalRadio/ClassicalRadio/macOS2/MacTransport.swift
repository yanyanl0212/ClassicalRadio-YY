#if os(macOS)
import SwiftUI

/// Play and pause for everything. Something with a length also gets 15 seconds back and ahead,
/// the next episode, and a line to drag along.
struct MacTransport: View {
    let item: PlaybackItem

    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isDragging = false
    @State private var draggedTime: Double = 0

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                if !item.isLive {
                    skipButton(seconds: -15)
                }
                playPauseButton
                if !item.isLive {
                    skipButton(seconds: 15)
                    MacBarButton(systemImage: "forward.end.fill", label: "下一集", symbolSize: MacMetrics.skipSymbol) {
                        player.playNextInQueue()
                    }
                    .disabled(player.podcastQueue.isEmpty)
                }
            }

            if !item.isLive {
                scrubber
            }
        }
    }

    private var playPauseButton: some View {
        Button {
            player.togglePlayPause()
        } label: {
            ZStack {
                Circle()
                    .fill(AppTheme.utilitySlate)
                if player.isBuffering && player.isPlaying {
                    ProgressView()
                        .controlSize(.small)
                        .tint(AppTheme.miniPlayerBackground)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: MacMetrics.playSymbol))
                        .foregroundStyle(AppTheme.miniPlayerBackground)
                }
            }
            .frame(width: MacMetrics.playButton, height: MacMetrics.playButton)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(player.isPlaying ? "暂停" : "播放")
        .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
    }

    private func skipButton(seconds: Int) -> some View {
        MacBarButton(
            systemImage: seconds < 0 ? "gobackward.\(-seconds)" : "goforward.\(seconds)",
            label: seconds < 0 ? "快退 \(-seconds) 秒" : "快进 \(seconds) 秒",
            symbolSize: MacMetrics.skipSymbol
        ) {
            player.skip(by: Double(seconds))
        }
    }

    /// The player moves only when the drag ends: every step on the way would be a new request for audio.
    private var scrubber: some View {
        HStack(spacing: 8) {
            Text(AudioPlayerManager.formatTime(isDragging ? draggedTime : player.currentTime))
            Slider(
                value: Binding(
                    get: { isDragging ? draggedTime : player.currentTime },
                    set: { newValue in
                        // A change with no drag around it, as from the keyboard or VoiceOver, has no end to wait for.
                        if isDragging {
                            draggedTime = newValue
                        } else {
                            player.seek(to: newValue)
                        }
                    }
                ),
                in: 0...max(player.duration, 1),
                onEditingChanged: { isEditing in
                    if isEditing {
                        draggedTime = player.currentTime
                        isDragging = true
                    } else if isDragging {
                        player.seek(to: draggedTime)
                        isDragging = false
                    }
                }
            )
            .controlSize(.small)
            .tint(AppTheme.utilitySlate)
            Text(AudioPlayerManager.formatTime(player.duration))
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(maxWidth: 380)
    }
}
#endif
