import SwiftUI

/// Every caption in one column, oldest at the top. Follows the current sentence until the user scrolls.
struct CaptionList: View {
    let onCopy: (String) -> Void

    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @State private var follow = CaptionFollow()

    /// Where the followed sentence rests, as a share of the height. Later sentences show below it.
    private static let restingPoint = UnitPoint(x: 0.5, y: 0.6)

    var body: some View {
        let lines = player.captionLines
        let status = player.captionStatus
        // The status takes the place of the current sentence, ahead of those not yet spoken.
        let lastSpokenID = lines.last { $0.phase != .upcoming }?.id

        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if lastSpokenID == nil, let status {
                            CaptionStatusView(status: status)
                        }
                        ForEach(lines) { line in
                            row(line)
                            if line.id == lastSpokenID, let status {
                                CaptionStatusView(status: status)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    // The last sentence can reach the resting point too.
                    .padding(.bottom, geometry.size.height * (1 - Self.restingPoint.y))
                    // A few sentences sit at the bottom, where the next one will appear.
                    .frame(minHeight: geometry.size.height, alignment: .bottom)
                }
                // Only a finger starts this. The list scrolling itself does not.
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6).onChanged { _ in
                        follow.userScrolled()
                    }
                )
                .onChange(of: follow.target(in: player.captionLines)) { _, _ in
                    scrollToTarget(proxy, animated: true)
                }
                .onAppear {
                    scrollToTarget(proxy, animated: false)
                }
                // A strip of its own under the list, so the pill never covers a sentence.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !follow.isFollowing {
                        returnButton(proxy)
                            .frame(maxWidth: .infinity)
                            .background(AppTheme.surfaceBackground)
                    }
                }
            }
        }
    }

    private func row(_ line: CaptionLine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.time)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(AppTheme.textSecondary.opacity(0.7))
            Text(verbatim: line.text)
                .font(line.phase == .current ? .title3.weight(.bold) : .body.weight(.medium))
                .foregroundStyle(textColor(for: line.phase))
                .lineSpacing(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                onCopy(line.text)
            } label: {
                Label("复制这句", systemImage: "doc.on.doc")
            }

            if let seekTime = line.seekTime {
                Button {
                    follow.resume()
                    player.seek(to: seekTime)
                } label: {
                    Label("从这里播放", systemImage: "play.fill")
                }
            }
        }
        .id(line.id)
    }

    private func textColor(for phase: CaptionLine.Phase) -> Color {
        switch phase {
        case .past: return AppTheme.textSecondary.opacity(0.8)
        case .current: return AppTheme.textPrimary
        case .upcoming: return AppTheme.textSecondary.opacity(0.45)
        }
    }

    private func returnButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            follow.resume()
            scrollToTarget(proxy, animated: true)
        } label: {
            Label("回到现在这句", systemImage: "arrow.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.surfaceBackground)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(AppTheme.utilitySlate))
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 10)
    }

    private func scrollToTarget(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let target = follow.target(in: player.captionLines) else { return }
        withAnimation(animated ? .easeInOut(duration: 0.35) : nil) {
            proxy.scrollTo(target, anchor: Self.restingPoint)
        }
        // A long jump lands off the mark, because the list only guesses the height of lines it has not shown yet.
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard follow.target(in: player.captionLines) == target else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(target, anchor: Self.restingPoint)
            }
        }
    }
}
