import SwiftUI

/// 电台与播客共用的睡眠定时闹钟按钮（支持拨动/滑动自由调节 1~120 分钟，统一使用深海蓝灰 #2B3A55）
struct SleepTimerMenuButton: View {
    /// Shown under the icon, as the buttons beside play have it. Without it the button is a small capsule.
    var title: String?

    @EnvironmentObject private var player: AudioPlayerManager
    @State private var isHovering = false
    @State private var showingPicker = false
    @State private var draftMinutes: Int = 30

    private let quickPresets = [15, 30, 45, 60]

    var body: some View {
        let isActive = player.isSleepTimerActive
        Button {
            if isActive && player.activeSleepMinutes > 0 {
                draftMinutes = player.activeSleepMinutes
            } else if draftMinutes <= 0 {
                draftMinutes = 30
            }
            showingPicker.toggle()
        } label: {
            if let title {
                VStack(spacing: 3) {
                    Image(systemName: isActive ? "alarm.fill" : "alarm")
                        .font(.system(size: 19, weight: .medium))
                        .frame(height: 24)
                    Text(player.sleepRemainingText ?? title)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(AppTheme.utilitySlate)
                .frame(width: 60, height: 50)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 4) {
                    Image(systemName: isActive ? "alarm.fill" : "alarm")
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(AppTheme.utilitySlate)
                    if let remaining = player.sleepRemainingText {
                        Text(remaining)
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(AppTheme.utilitySlate)
                    }
                }
                .padding(.horizontal, isActive ? 7 : 5)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(
                        isActive
                            ? AppTheme.utilityActiveBackground
                            : (isHovering ? AppTheme.utilitySoftBackground : Color.clear)
                    )
                )
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppTheme.utilitySlate)
        .tint(AppTheme.utilitySlate)
        .onHover { isHovering = $0 }
        .help(player.sleepRemainingText.map { "定时关闭剩余 \($0)" } ?? "定时关闭")
        .accessibilityLabel("定时关闭")
        // Opens upward: the button sits at the bottom of the player page.
        .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
            sleepTimerPopoverContent
                .presentationCompactAdaptation(.popover)
        }
    }

    private var sleepTimerPopoverContent: some View {
        VStack(spacing: 12) {
            HStack {
                Label("定时关闭", systemImage: "alarm")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                if let remaining = player.sleepRemainingText {
                    Text("剩余 \(remaining)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                }
            }

            Picker("定时分钟", selection: $draftMinutes) {
                ForEach(1...120, id: \.self) { minute in
                    Text("\(minute) 分钟").tag(minute)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 128)
            .clipped()

            // 快捷预设
            HStack(spacing: 6) {
                ForEach(quickPresets, id: \.self) { preset in
                    let isSelected = draftMinutes == preset
                    Button {
                        draftMinutes = preset
                    } label: {
                        Text("\(preset)分")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isSelected ? .white : AppTheme.utilitySlate)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(isSelected ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                if player.isSleepTimerActive {
                    Button {
                        player.setSleepTimerMinutes(0)
                        showingPicker = false
                    } label: {
                        Text("关闭定时")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(AppTheme.utilitySoftBackground))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    player.setSleepTimerMinutes(draftMinutes)
                    showingPicker = false
                } label: {
                    Text(player.isSleepTimerActive ? "更新定时" : "开始定时")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(AppTheme.utilitySlate))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 264)
    }
}
