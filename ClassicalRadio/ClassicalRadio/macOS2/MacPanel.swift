#if os(macOS)
import SwiftUI

/// What the panel on the right of the window shows. Captions will be one more case.
enum MacPanel {
    case nowPlaying
    case list

    /// A station lists the tracks it played. Everything else lists what plays next.
    func title(for item: PlaybackItem) -> String {
        switch self {
        case .nowPlaying: return "正在播放"
        case .list: return item.isLive ? "曲目列表" : "播放列表"
        }
    }

    var systemImage: String {
        switch self {
        case .nowPlaying: return "sidebar.right"
        case .list: return "list.bullet"
        }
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
