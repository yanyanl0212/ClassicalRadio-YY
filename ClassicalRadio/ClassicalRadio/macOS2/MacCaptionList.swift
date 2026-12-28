#if os(macOS)
import SwiftUI

/// Every caption in one column, oldest at the top, as on the phone.
/// Follows the current sentence until the user scrolls.
struct MacCaptionList: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @State private var follow = CaptionFollow()
    /// The body reads nothing from it, so a scroll does not redraw the list.
    @State private var browse = CaptionBrowse()

    /// Where the followed sentence rests, as a share of the height. Later sentences show below it.
    private static let restingPoint = UnitPoint(x: 0.5, y: 0.6)
    private static let scrollSpace = "captions"

    var body: some View {
        let lines = player.captionLines
        let status = player.captionStatus
        // The status takes the place of the current sentence, ahead of those not yet spoken.
        let lastSpokenID = lines.last { $0.phase != .upcoming }?.id

        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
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
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    // The last sentence can reach the resting point too.
                    .padding(.bottom, geometry.size.height * (1 - Self.restingPoint.y))
                    // A few sentences sit at the bottom, where the next one will appear.
                    .frame(minHeight: geometry.size.height, alignment: .bottom)
                }
                .coordinateSpace(name: Self.scrollSpace)
                .background {
                    MacScrollWatcher(onScroll: userScrolled(isCoasting:))
                }
                .onPreferenceChange(LineMiddlesKey.self) { middles in
                    let nearest = CaptionFollow.line(nearest: geometry.size.height / 2, among: middles)
                    if browse.lineID != nearest {
                        browse.lineID = nearest
                    }
                }
                .overlay {
                    CaptionBrowseLine(browse: browse, lines: lines, follow: $follow)
                }
                // A reader with the pointer over the list is not sent back. The wait starts when it leaves.
                .onHover { isOver in
                    browse.isHeld = isOver
                    if !isOver {
                        browse.lastScrolled = Date()
                    }
                }
                .onChange(of: follow.target(in: lines)) { _, _ in
                    scrollToTarget(proxy, animated: true)
                }
                .onAppear {
                    scrollToTarget(proxy, animated: false)
                }
                // Live radio has no line to play from, and comes back by itself all the same.
                .task(id: follow.isFollowing) {
                    guard !follow.isFollowing else { return }
                    await browse.waitUntilLeftAlone()
                    if !Task.isCancelled {
                        follow.resume()
                    }
                }
                // A strip of its own under the list, so the button never covers a sentence.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !follow.isFollowing {
                        Button {
                            follow.resume()
                        } label: {
                            Label("回到现在这句", systemImage: "arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                    }
                }
            }
        }
    }

    private func row(_ line: CaptionLine) -> some View {
        CaptionLineText(line: line, growsWhenCurrent: follow.isFollowing)
            .background {
                // Only lines that playback can jump to, and only while the user browses.
                if !follow.isFollowing, line.seekTime != nil {
                    GeometryReader { row in
                        Color.clear.preference(
                            key: LineMiddlesKey.self,
                            value: [line.id: row.frame(in: .named(Self.scrollSpace)).midY]
                        )
                    }
                }
            }
            // One click must not move playback: a click may only be meant to bring the window forward.
            .onTapGesture(count: 2) {
                play(from: line)
            }
            .contextMenu {
                Button("复制这句") {
                    MacPasteboard.copy(line.text)
                }
                if line.seekTime != nil {
                    Button("从这里播放") {
                        play(from: line)
                    }
                }
                Divider()
                Button("复制全部字幕") {
                    MacPasteboard.copy(player.copyAllSubtitlesToClipboard())
                }
            }
            .id(line.id)
    }

    private func play(from line: CaptionLine) {
        guard let seekTime = line.seekTime else { return }
        follow.resume()
        player.seek(to: seekTime)
    }

    /// - Parameter isCoasting: The list still rolls after the fingers have left. That alone does not
    ///   stop the following, or a roll would undo the button that returns to the current sentence.
    private func userScrolled(isCoasting: Bool) {
        browse.lastScrolled = Date()
        if follow.isFollowing && !isCoasting {
            follow.userScrolled()
        }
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

/// Tells when the user turns the wheel or slides two fingers over this view.
/// The list scrolling by itself sends no such event, so the two cannot be mistaken for each other.
private struct MacScrollWatcher: NSViewRepresentable {
    /// The argument tells that the list only rolls on after the fingers have left.
    let onScroll: (_ isCoasting: Bool) -> Void

    func makeNSView(context: Context) -> WatcherView {
        WatcherView()
    }

    func updateNSView(_ view: WatcherView, context: Context) {
        view.onScroll = onScroll
    }

    final class WatcherView: NSView {
        var onScroll: ((_ isCoasting: Bool) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                // Fingers that only rest on the trackpad send an event that moves nothing.
                if let self, event.window === window, event.scrollingDeltaY != 0,
                   bounds.contains(convert(event.locationInWindow, from: nil)) {
                    onScroll?(!event.momentumPhase.isEmpty)
                }
                return event
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}
#endif
