#if os(macOS)
import AVKit
import SwiftUI

/// The right end of the player bar: speed for what has a length, the sleep timer and where the sound goes.
struct MacPlayerTools: View {
    let item: PlaybackItem
    let isCompact: Bool
    @Binding var panel: MacPanel?

    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        HStack(spacing: 6) {
            if !item.isLive {
                speedMenu
            }
            MacSleepTimerButton(showsRemainingTime: !isCompact)
            MacRoutePicker(player: player.activeAVPlayer)
                .frame(width: 28, height: 28)
            panelToggle(.list)
            panelToggle(.nowPlaying)
        }
    }

    private func panelToggle(_ kind: MacPanel) -> some View {
        MacBarButton(systemImage: kind.systemImage, label: kind.title(for: item)) {
            panel = panel == kind ? nil : kind
        }
        .foregroundStyle(panel == kind ? AnyShapeStyle(.tint) : AnyShapeStyle(AppTheme.utilitySlate))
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
                .monospacedDigit()
                .foregroundStyle(abs(player.playbackRate - 1) < 0.01 ? AppTheme.utilitySlate : AppTheme.warningAmber)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("播放倍速")
        .accessibilityLabel("播放倍速")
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
