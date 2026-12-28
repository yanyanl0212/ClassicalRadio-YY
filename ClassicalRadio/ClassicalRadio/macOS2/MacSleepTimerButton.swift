#if os(macOS)
import SwiftUI

/// Stops playback after 1 to 120 minutes, set in a popover above the button.
struct MacSleepTimerButton: View {
    /// The time left shows beside the icon. Without room for it, the tooltip still tells it.
    let showsRemainingTime: Bool

    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isChoosing = false
    @State private var minutes = 30.0

    private let presets = [15, 30, 45, 60]

    var body: some View {
        Button {
            if player.isSleepTimerActive {
                minutes = Double(player.activeSleepMinutes)
            }
            isChoosing = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: player.isSleepTimerActive ? "alarm.fill" : "alarm")
                    .font(MacMetrics.toolFont)
                if showsRemainingTime, let remaining = player.sleepRemainingText {
                    Text(remaining)
                        .font(.callout.monospacedDigit())
                }
            }
            .frame(minWidth: MacMetrics.toolButton, minHeight: MacMetrics.toolButton)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(player.sleepRemainingText.map { "定时关闭剩余 \($0)" } ?? "定时关闭")
        .accessibilityLabel("定时关闭")
        .popover(isPresented: $isChoosing, arrowEdge: .top) {
            chooser
        }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("定时关闭")
                    .font(.headline)
                Spacer()
                if let remaining = player.sleepRemainingText {
                    Text("剩余 \(remaining)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Slider(value: $minutes, in: 1...120, step: 1)
                Text("\(Int(minutes)) 分钟")
                    .monospacedDigit()
                    .frame(width: 64, alignment: .trailing)
            }

            HStack {
                ForEach(presets, id: \.self) { preset in
                    Button("\(preset)分") {
                        minutes = Double(preset)
                    }
                }
            }
            .controlSize(.small)

            HStack {
                if player.isSleepTimerActive {
                    Button("关闭定时") {
                        player.setSleepTimerMinutes(0)
                        isChoosing = false
                    }
                }
                Spacer()
                Button(player.isSleepTimerActive ? "更新定时" : "开始定时") {
                    player.setSleepTimerMinutes(Int(minutes))
                    isChoosing = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}
#endif
