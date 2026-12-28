import SwiftUI

/// The small mark after the name of a station: red while it plays, gray while it is paused.
struct LiveTag: View {
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        Group {
            if player.isPlaying {
                HStack(spacing: 3) {
                    Circle()
                        .frame(width: 5, height: 5)
                    Text(verbatim: "LIVE")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(AppTheme.liveBadge))
            } else {
                Text("已暂停")
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(AppTheme.neutralChipBackground))
            }
        }
        .font(.system(size: 9, weight: .bold))
        .fixedSize()
    }
}
