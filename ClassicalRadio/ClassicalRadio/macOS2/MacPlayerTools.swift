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
                .frame(width: MacMetrics.toolButton, height: MacMetrics.toolButton)
            MacBarToggle(
                title: MacPanel.captions.title(for: item),
                systemImage: MacPanel.captions.systemImage,
                showsTitle: !isCompact,
                // Lit while captions are on, also when the panel shows something else.
                isOn: Binding(
                    get: { player.captionsAreOn },
                    set: { _ in MacPanel.captionsButtonPressed(panel: $panel, player: player) }
                )
            )
            panelToggle(.list, showsTitle: !isCompact)
            panelToggle(.nowPlaying, showsTitle: false)
        }
    }

    private func panelToggle(_ kind: MacPanel, showsTitle: Bool) -> some View {
        MacBarToggle(
            title: kind.title(for: item),
            systemImage: kind.systemImage,
            showsTitle: showsTitle,
            isOn: Binding(
                get: { panel == kind },
                set: { panel = $0 ? kind : nil }
            )
        )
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
