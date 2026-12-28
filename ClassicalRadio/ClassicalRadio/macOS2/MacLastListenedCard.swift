#if os(macOS)
import SwiftUI

/// The way back to what was heard before: the other kind while something plays, the last thing heard while nothing does.
struct MacLastListenedCard: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    private var target: ResumeTarget? {
        let target = player.currentItem == nil ? player.lastListened : player.switchBackTarget
        // A station the user has since removed is not offered.
        if case .radio(let station) = target {
            return store.subscription(id: station.id).map(ResumeTarget.radio)
        }
        return target
    }

    var body: some View {
        if let target {
            VStack(alignment: .leading, spacing: 6) {
                Text("上次在听")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    CoverTileView(tile: cover(of: target).tile)
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: title(of: target))
                            .font(.callout.weight(.medium))
                        Text(verbatim: detail(of: target))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }

                Button(actionTitle(of: target)) {
                    player.resume(target)
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.separator))
            .padding(8)
        }
    }

    private func cover(of target: ResumeTarget) -> Cover {
        switch target {
        case .radio(let station):
            return .radio(stationName: station.name, track: nil)
        case .podcast(let entry):
            return .podcast(
                name: entry.podcastName,
                episodeImage: entry.episode.artworkURL,
                podcastImage: PodcastCoverStore.shared.url(for: entry.subscriptionID)
            )
        }
    }

    private func title(of target: ResumeTarget) -> String {
        switch target {
        case .radio(let station): return station.name
        case .podcast(let entry): return entry.episode.title
        }
    }

    private func detail(of target: ResumeTarget) -> String {
        switch target {
        case .radio:
            return "电台"
        case .podcast(let entry):
            if entry.completed {
                return "已听完"
            }
            if let position = entry.resumePosition {
                return "停在 \(AudioPlayerManager.formatTime(position))"
            }
            return entry.podcastName
        }
    }

    private func actionTitle(of target: ResumeTarget) -> String {
        switch target {
        case .radio: return "回到直播"
        case .podcast: return "接着听"
        }
    }
}
#endif
