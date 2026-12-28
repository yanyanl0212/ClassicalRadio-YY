#if os(macOS)
import SwiftUI

/// What is playing, large: the cover, then the track of a station or the notes of an episode.
struct MacNowPlayingPanel: View {
    let item: PlaybackItem

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var isShowingStation = false
    @State private var shownNotes: EpisodeNotesPayload?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let cover = player.currentCover {
                    artwork(cover)
                        .frame(maxWidth: 260)
                        .frame(maxWidth: .infinity)
                }
                if item.isLive {
                    station
                } else {
                    episode
                }
            }
            .padding(16)
        }
        .sheet(item: $shownNotes) { notes in
            EpisodeNotesSheetView(payload: notes)
        }
    }

    /// A station with a matched album shows it as a record, as on the phone.
    @ViewBuilder
    private func artwork(_ cover: Cover) -> some View {
        if item.isLive && cover.imageURL != nil {
            VinylRecord(cover: cover, isTurning: player.isPlaying && !player.isBuffering)
                .help("点一下停止或继续转动")
        } else {
            CoverView(cover: cover)
        }
    }

    @ViewBuilder
    private var station: some View {
        HStack(spacing: 6) {
            Text(verbatim: item.title)
                .font(.title3.weight(.semibold))
            MacLiveTag()
            Spacer()
            if let subscription = store.subscription(id: item.subscriptionID) {
                Button {
                    isShowingStation = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
                .help("电台介绍")
                .accessibilityLabel("电台介绍")
                .popover(isPresented: $isShowingStation) {
                    MacSubscriptionInfo(subscription: subscription)
                }
            }
        }

        if let track = player.shownTrackTitle {
            MacTrackCard(rawTitle: track, stationName: item.title)
        } else {
            Text(verbatim: player.nowPlayingLine)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var episode: some View {
        HStack(alignment: .top) {
            Text(verbatim: item.title)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            MacNowPlayingHeart(item: item)
                .buttonStyle(.borderless)
        }

        Text(verbatim: player.nowPlayingLine)
            .foregroundStyle(.secondary)

        if let notes = EpisodeNotesPayload.from(playbackItem: item), notes.hasNotes {
            Text(verbatim: notes.previewText)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .lineLimit(4)
            Button("展开") {
                shownNotes = notes
            }
            .buttonStyle(.link)
        }
    }
}
#endif
