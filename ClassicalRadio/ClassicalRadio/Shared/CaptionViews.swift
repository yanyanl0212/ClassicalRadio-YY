import SwiftUI
#if os(iOS)
import UIKit
#endif

/// One caption with its time: gray once spoken, large and dark while it is spoken, faint before.
struct CaptionLineText: View {
    let line: CaptionLine
    /// False while the reader browses. Every line then keeps its height when the sentence spoken changes,
    /// so the lines being read do not move.
    var growsWhenCurrent = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.time)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(AppTheme.textSecondary.opacity(0.7))
            Text(verbatim: line.text)
                .font(line.phase == .current && growsWhenCurrent ? .title3.weight(.bold) : .body.weight(.medium))
                .foregroundStyle(textColor(for: line.phase))
                .lineSpacing(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func textColor(for phase: CaptionLine.Phase) -> Color {
        switch phase {
        case .past: return AppTheme.textSecondary.opacity(0.8)
        case .current: return AppTheme.textPrimary
        case .upcoming: return AppTheme.textSecondary.opacity(0.45)
        }
    }
}

/// Says why there is no sentence to show, and offers the way out when recognition has stopped.
struct CaptionStatusView: View {
    let status: CaptionStatus

    #if os(iOS)
    private static let settingsAddress = UIApplication.openSettingsURLString
    #else
    private static let settingsAddress = "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition"
    private static let dictationAddress = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation"
    #endif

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
                    if status.needsDictation {
                        // The phone has no address for that page. Its message says where it is.
                        #if os(macOS)
                        actionButton("去打开") {
                            if let url = URL(string: Self.dictationAddress) {
                                openURL(url)
                            }
                        }
                        #endif
                    } else if status.needsSettings {
                        actionButton("打开系统设置") {
                            if let url = URL(string: Self.settingsAddress) {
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

extension View {
    /// Captions of what starts playing are recognized in the language saved for its station or podcast.
    func usesSavedCaptionLanguage() -> some View {
        modifier(SavedCaptionLanguage())
    }
}

private struct SavedCaptionLanguage: ViewModifier {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    func body(content: Content) -> some View {
        content.onChange(of: player.currentItem) { _, item in
            if let item {
                player.transcriber.selectedLanguage = store.speechLanguage(for: item.subscriptionID)
            }
        }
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

/// What the browsing line points at. Only the line observes it.
@Observable
final class CaptionBrowse {
    var lineID: CaptionLine.ID?
    @ObservationIgnored var lastScrolled = Date()
    /// True while the pointer is over the list on the Mac: the reader is still reading.
    @ObservationIgnored var isHeld = false

    /// Returns when the reader has left the list alone for long enough, or when the task is cancelled.
    func waitUntilLeftAlone() async {
        while !Task.isCancelled {
            let rest = CaptionFollow.secondsBeforeFollowing(
                sinceLastScroll: Date().timeIntervalSince(lastScrolled),
                isHeld: isHeld
            )
            if rest <= 0 {
                return
            }
            try? await Task.sleep(for: .seconds(rest))
        }
    }
}

/// A line across the middle of the list while the user browses. The sentence under it is the one to play from.
struct CaptionBrowseLine: View {
    let browse: CaptionBrowse
    let lines: [CaptionLine]
    @Binding var follow: CaptionFollow

    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        let line = lines.first { $0.id == browse.lineID }

        HStack(spacing: 6) {
            if let line, let seekTime = line.seekTime {
                // Faint, as sentences pass under it. Each already shows its own time.
                DashedLine()
                    .stroke(AppTheme.textSecondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(height: 1)
                    // The list under it still scrolls.
                    .allowsHitTesting(false)

                Button {
                    follow.resume()
                    player.seek(to: seekTime)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.surfaceBackground)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(AppTheme.utilitySlate))
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
                        .padding(9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("从这里播放")
                #if os(macOS)
                .help("从这里播放")
                #endif
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 5)
        .task(id: browse.lineID == nil) {
            guard browse.lineID != nil else { return }
            await browse.waitUntilLeftAlone()
            if !Task.isCancelled {
                follow.resume()
            }
        }
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// Where the middle of each line on screen is, from the top of the list.
struct LineMiddlesKey: PreferenceKey {
    static let defaultValue: [CaptionLine.ID: CGFloat] = [:]

    static func reduce(value: inout [CaptionLine.ID: CGFloat], nextValue: () -> [CaptionLine.ID: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}
