import SwiftUI
import UIKit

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

/// Says why there is no sentence to show, and offers the way out when recognition has stopped.
struct CaptionStatusView: View {
    let status: CaptionStatus

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(status.text)
                if status.isListening {
                    ListeningDots()
                }
            }
            .font(.subheadline)
            .foregroundStyle(status.canRetry ? AppTheme.warningAmber : AppTheme.textSecondary)

            if status.canRetry {
                HStack(spacing: 8) {
                    if status.needsSettings {
                        actionButton("打开系统设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                    actionButton("重试") {
                        AudioPlayerManager.shared.transcriber.retry()
                    }
                }
            }
        }
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                .foregroundStyle(AppTheme.utilitySlate)
        }
        .buttonStyle(.plain)
    }
}

/// Three dots lit in turn: the app is listening and has not stopped.
private struct ListeningDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let lit = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .frame(width: 4, height: 4)
                        .opacity(index == lit ? 1 : 0.25)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
