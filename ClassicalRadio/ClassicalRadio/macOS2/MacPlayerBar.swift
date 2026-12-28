#if os(macOS)
import SwiftUI

/// The bar along the bottom of the window. It is always there: what is playing, the transport, and the tools.
struct MacPlayerBar: View {
    /// A narrow window: the bar keeps every control and drops the words beside them.
    let isCompact: Bool
    @Binding var panel: MacPanel?

    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var recorder = RadioRecorder.shared

    @State private var isHoveringNowPlaying = false

    var body: some View {
        HStack(spacing: 12) {
            if let item = player.currentItem {
                nowPlaying(item)
                    .frame(width: isCompact ? 190 : 250, alignment: .leading)
                MacTransport(item: item)
                    .frame(maxWidth: .infinity)
                MacPlayerTools(item: item, isCompact: isCompact, panel: $panel)
            } else {
                Image(systemName: "music.note")
                    .foregroundStyle(AppTheme.utilitySlate)
                Text("选择电台或播客单集开始收听")
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .frame(height: MacMetrics.barHeight)
        .background(.bar)
        .alert("录音", isPresented: Binding(
            get: { recorder.errorMessage != nil },
            set: { if !$0 { recorder.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(recorder.errorMessage ?? "")
        }
    }

    /// The cover and the name open and close the now playing panel. The heart beside them acts on its own.
    private func nowPlaying(_ item: PlaybackItem) -> some View {
        HStack(spacing: 6) {
            Button {
                panel = panel == .nowPlaying ? nil : .nowPlaying
            } label: {
                HStack(spacing: 10) {
                    if let cover = player.currentCover {
                        CoverView(cover: cover)
                            .frame(width: 48, height: 48)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.kindName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Text(verbatim: item.title)
                                .fontWeight(.semibold)
                            if item.isLive {
                                MacLiveTag()
                            }
                        }
                        Text(verbatim: player.errorMessage ?? player.nowPlayingLine)
                            .font(.callout)
                            .foregroundStyle(player.errorMessage == nil ? AppTheme.textSecondary : AppTheme.destructive)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(4)
                .background(
                    Color.primary.opacity(isHoveringNowPlaying ? 0.06 : 0),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHoveringNowPlaying = $0 }
            .help(MacPanel.nowPlaying.title(for: item))
            .accessibilityHint(MacPanel.nowPlaying.title(for: item))

            MacNowPlayingHeart(item: item)
                .buttonStyle(.borderless)
        }
    }
}

/// The mark after the name of a station: red while it plays, gray while it is paused.
struct MacLiveTag: View {
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        Group {
            if player.isPlaying {
                HStack(spacing: 3) {
                    Circle()
                        .frame(width: 6, height: 6)
                    Text(verbatim: "LIVE")
                }
                .foregroundStyle(AppTheme.liveBadge)
            } else {
                Text("已暂停")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption2.weight(.bold))
        .fixedSize()
    }
}

/// An icon button of the player bar, in a square large enough for a pointer to hit easily.
struct MacBarButton: View {
    let systemImage: String
    /// Says what a click does, for the tooltip and VoiceOver.
    let label: String
    var symbolSize = MacMetrics.toolSymbol
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: symbolSize, weight: .medium))
                .frame(width: MacMetrics.toolButton, height: MacMetrics.toolButton)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}
#endif
