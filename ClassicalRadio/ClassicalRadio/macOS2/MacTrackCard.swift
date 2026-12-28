#if os(macOS)
import SwiftUI

/// The track a station is playing: its full name, the heart, copy, and the way to Apple Music.
struct MacTrackCard: View {
    let rawTitle: String
    let stationName: String

    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @State private var isCopied = false
    @State private var isExplainingMatch = false
    /// Set when the search ran without an answer worth keeping, such as with no network.
    @State private var unkeptLookup: AppleMusicLookup?

    private var lookup: AppleMusicLookup? {
        favorites.appleMusicLookup(for: rawTitle) ?? unkeptLookup
    }

    var body: some View {
        let track = TrackTitleParts(rawTitle)
        let isSaved = favorites.isFavorited(rawTitle: rawTitle, stationName: stationName)

        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: track.title)
                            .fontWeight(.semibold)
                        if let artist = track.artist {
                            Text(verbatim: artist)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    MacHeartButton(isSaved: isSaved, label: isSaved ? "取消收藏当前曲目" : "收藏当前曲目") {
                        favorites.toggleFavorite(rawTitle: rawTitle, stationName: stationName)
                    }
                    // Apple Music does not find every track. The name is then needed for a search by hand.
                    Button(action: copy) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    }
                    .help(isCopied ? "已复制" : "复制曲名")
                    .accessibilityLabel(isCopied ? "已复制" : "复制曲名")
                }

                Divider()

                appleMusicRow
            }
            .buttonStyle(.borderless)
            .padding(4)
        }
        .task(id: rawTitle) {
            unkeptLookup = nil
            unkeptLookup = await favorites.lookUpInAppleMusic(rawTitle: rawTitle)
        }
    }

    /// Says what Apple Music has before the user leaves for it.
    @ViewBuilder
    private var appleMusicRow: some View {
        if let lookup {
            HStack(spacing: 6) {
                MacAppleMusicStatus(level: lookup.level)
                if lookup.needsMatchNote {
                    Button {
                        isExplainingMatch = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .help(AppleMusicLookup.matchNoteTitle)
                    .accessibilityLabel(AppleMusicLookup.matchNoteTitle)
                    .popover(isPresented: $isExplainingMatch) {
                        Text(AppleMusicLookup.matchNote)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14)
                            .frame(width: 260)
                    }
                }
                Spacer(minLength: 4)
                Button(lookup.level.openActionTitle) {
                    if let url = lookup.url {
                        openURL(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        } else {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在 Apple Music 里找…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func copy() {
        MacPasteboard.copy(rawTitle)
        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            isCopied = false
        }
    }
}
#endif
