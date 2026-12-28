#if os(macOS)
import SwiftUI

/// What the panel on the right of the window shows.
enum MacPanel {
    case nowPlaying
    case captions
    case list

    /// A station lists the tracks it played. Everything else lists what plays next.
    func title(for item: PlaybackItem) -> String {
        title(isLive: item.isLive)
    }

    func title(isLive: Bool) -> String {
        switch self {
        case .nowPlaying: return "正在播放"
        case .captions: return "字幕"
        case .list: return isLive ? "曲目列表" : "播放列表"
        }
    }

    var systemImage: String {
        switch self {
        case .nowPlaying: return "sidebar.right"
        case .captions: return "captions.bubble"
        case .list: return "list.bullet"
        }
    }

    /// What the 字幕 button does. It turns captions on and shows them. While another panel covers them
    /// they go on, so what was recognised is there on the way back, and the button only shows them.
    /// It turns them off while they are in sight, and the panel goes back to what plays.
    @MainActor
    static func captionsButtonPressed(panel: Binding<MacPanel?>, player: AudioPlayerManager) {
        if player.captionsAreOn && panel.wrappedValue == .captions {
            player.toggleCaptions()
            panel.wrappedValue = .nowPlaying
            return
        }
        if !player.captionsAreOn {
            player.toggleCaptions()
        }
        panel.wrappedValue = .captions
    }
}

/// The panel with its name and a button to close it.
struct MacPanelView: View {
    let panel: MacPanel
    let item: PlaybackItem
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(panel.title(for: item))
                    .font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("关闭")
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            switch panel {
            case .nowPlaying:
                MacNowPlayingPanel(item: item)
            case .captions:
                MacCaptionsPanel(item: item)
            case .list:
                if item.isLive {
                    MacTrackHistoryList(stationID: item.subscriptionID)
                } else {
                    MacQueuePanel()
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
#endif
