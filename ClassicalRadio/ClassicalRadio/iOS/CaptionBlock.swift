import SwiftUI

/// The two sentences shown on the player page while captions are on.
struct CaptionBlock: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    var body: some View {
        let current = player.displayedCurrentLine
        let previous = player.displayedPreviousLine

        VStack(alignment: .leading, spacing: 5) {
            if !current.isEmpty {
                if !previous.isEmpty {
                    Text(verbatim: previous)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.8))
                        .lineLimit(2)
                }
                Text(verbatim: current)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(3)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: current)
            }
            if let status = player.captionStatus {
                CaptionStatusView(status: status)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.utilityCardSoftTint))
        .contentShape(Rectangle())
        .accessibilityHint("打开全部字幕")
    }
}
