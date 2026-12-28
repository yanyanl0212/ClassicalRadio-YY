#if os(macOS)
import AVKit
import SwiftUI

/// The right end of the player bar: the volume, speed for what has a length, the sleep timer,
/// recording for a station, and where the sound goes.
struct MacPlayerTools: View {
    let item: PlaybackItem
    let isCompact: Bool
    @Binding var panel: MacPanel?

    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        HStack(spacing: 6) {
            MacVolumeControl(showsSlider: !isCompact)
            if !item.isLive {
                speedMenu
            }
            MacSleepTimerButton(showsRemainingTime: !isCompact)
            if item.isLive {
                MacRecordButton(station: item, showsElapsedTime: !isCompact)
            }
            MacRoutePicker(player: player.activeAVPlayer)
                .frame(width: MacMetrics.toolButton, height: MacMetrics.toolButton)
            MacBarToggle(
                title: MacPanel.captions.title(for: item),
                systemImage: MacPanel.captions.systemImage,
                showsTitle: !isCompact,
                isOn: Binding(
                    get: { panel == .captions },
                    set: { _ in MacPanel.captionsButtonPressed(panel: $panel, player: player) }
                )
            )
            MacBarToggle(
                title: MacPanel.list.title(for: item),
                systemImage: MacPanel.list.systemImage,
                showsTitle: !isCompact,
                isOn: Binding(
                    get: { panel == .list },
                    set: { panel = $0 ? .list : .nowPlaying }
                )
            )
        }
    }

    private var speedMenu: some View {
        Menu {
            ForEach(PlaybackSpeed.all, id: \.self) { rate in
                Toggle(PlaybackSpeed.text(rate), isOn: Binding(
                    get: { abs(player.playbackRate - rate) < 0.01 },
                    set: { _ in player.setPlaybackRate(rate) }
                ))
            }
        } label: {
            Text(PlaybackSpeed.text(player.playbackRate))
                .font(MacMetrics.toolFont.monospacedDigit())
                .foregroundStyle(abs(player.playbackRate - 1) < 0.01 ? AppTheme.utilitySlate : AppTheme.warningAmber)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("播放倍速")
        .accessibilityLabel("播放倍速")
    }
}

/// The app's own volume: a speaker that mutes and a short slider.
/// Without room for the slider, the speaker opens it in a popover.
private struct MacVolumeControl: View {
    let showsSlider: Bool

    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isChoosing = false

    var body: some View {
        HStack(spacing: 2) {
            Button {
                if showsSlider {
                    player.toggleMute()
                } else {
                    isChoosing = true
                }
            } label: {
                Group {
                    if player.isMuted || player.volume == 0 {
                        Image(systemName: "speaker.slash.fill")
                    } else {
                        Image(systemName: "speaker.wave.3.fill", variableValue: Double(player.volume))
                    }
                }
                .font(MacMetrics.toolFont)
                .frame(width: MacMetrics.toolButton, height: MacMetrics.toolButton)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("音量")
            .accessibilityLabel(showsSlider ? (player.isMuted || player.volume == 0 ? "取消静音" : "静音") : "音量")
            .popover(isPresented: $isChoosing, arrowEdge: .top) {
                MacVolumeControl(showsSlider: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }

            if showsSlider {
                Slider(value: $player.volume, in: 0...1)
                    .controlSize(.small)
                    .frame(width: 72)
                    .accessibilityLabel("音量")
            }
        }
    }
}

/// Saves the station to a file. A click starts, the next one stops.
private struct MacRecordButton: View {
    let station: PlaybackItem
    /// How long it has recorded shows beside the icon, where there is room.
    let showsElapsedTime: Bool

    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var recorder = RadioRecorder.shared

    var body: some View {
        let startedAt = recorder.startedAt
        let label = startedAt == nil ? "录音" : "停止录音"

        Button {
            recorder.toggle(station: station)
        } label: {
            HStack(spacing: 4) {
                if let startedAt {
                    Group {
                        Image(systemName: "stop.circle.fill")
                            .font(MacMetrics.toolFont)
                        if showsElapsedTime {
                            Text(startedAt, style: .timer)
                                .font(.callout.monospacedDigit())
                        }
                    }
                    .foregroundStyle(AppTheme.liveBadge)
                } else {
                    Image(systemName: "record.circle")
                        .font(MacMetrics.toolFont)
                }
            }
            .frame(minWidth: MacMetrics.toolButton, minHeight: MacMetrics.toolButton)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!recorder.canToggle(isPlaying: player.isPlaying))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A button of the player bar that stays lit while what it names is on.
struct MacBarToggle: View {
    let title: String
    let systemImage: String
    /// False where the bar has no room for words. The tooltip still says them.
    let showsTitle: Bool
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            if showsTitle {
                Label(title, systemImage: systemImage)
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: systemImage)
            }
        }
        .toggleStyle(.button)
        .controlSize(.large)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The system's own button for AirPlay and the other outputs.
private struct MacRoutePicker: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(AppTheme.nsUtilitySlate, for: .normal)
        picker.setRoutePickerButtonColor(AppTheme.nsUtilityHover, for: .normalHighlighted)
        picker.setRoutePickerButtonColor(AppTheme.nsUtilityActive, for: .active)
        picker.setRoutePickerButtonColor(AppTheme.nsUtilityActive, for: .activeHighlighted)
        picker.toolTip = "音频投送"
        picker.setAccessibilityLabel("音频投送")
        return picker
    }

    func updateNSView(_ picker: AVRoutePickerView, context: Context) {
        picker.player = player
    }
}
#endif
