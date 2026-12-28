#if os(macOS)
import SwiftUI

/// The saved tracks, each with what Apple Music has for it.
struct MacFavoriteTracksPage: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    /// Room for the longest thing said about Apple Music.
    private static let actionsWidth: CGFloat = 132

    var body: some View {
        Group {
            if favorites.tracks.isEmpty {
                ContentUnavailableView {
                    Label("还没有收藏曲目", systemImage: "heart")
                } description: {
                    Text("听电台时点曲目旁边的红心，就收藏到这里。")
                }
            } else {
                List {
                    MacMineHeader(actionsWidth: Self.actionsWidth)
                    ForEach(favorites.tracks, content: row)
                }
            }
        }
        .task {
            await favorites.matchPendingTracksIfNeeded()
        }
    }

    private func row(for track: FavoriteTrack) -> some View {
        let parts = TrackTitleParts(track.rawTitle)
        let isSearching = favorites.processingTrackIDs.contains(track.id)
            || (track.status == .pending && track.matchLevel == nil)

        return MacMineRow(
            cover: Cover(name: track.stationName, imageURL: track.artworkURL),
            title: parts.title,
            detail: parts.artist ?? "",
            source: track.stationName,
            time: MacDay.date(track.savedAt),
            actionsWidth: Self.actionsWidth
        ) { isHovered in
            if isHovered {
                Button {
                    openInAppleMusic(track)
                } label: {
                    Image(systemName: "arrow.up.right")
                }
                .help(track.effectiveMatchLevel.openActionTitle)
                Button {
                    copy(track)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .help("复制曲名")
            } else if isSearching {
                Text("正在找")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                MacAppleMusicStatus(level: track.effectiveMatchLevel)
            }
        }
        .contextMenu {
            Button(track.effectiveMatchLevel.openActionTitle) {
                openInAppleMusic(track)
            }
            Button("再找一次") {
                Task { await favorites.matchTrackInBackground(trackID: track.id, useBroadQueryOnly: true) }
            }
            Button("复制曲名") {
                copy(track)
            }
            Divider()
            Button("删除收藏", role: .destructive) {
                favorites.delete(track)
            }
        }
    }

    private func openInAppleMusic(_ track: FavoriteTrack) {
        if let url = track.appleMusicOpenURL {
            openURL(url)
            return
        }
        Task {
            let result = await favorites.openOrMarkInAppleMusic(trackID: track.id, addToPlaylist: false)
            if !result.didWriteDirectly, let url = result.urlToOpen {
                openURL(url)
            }
        }
    }

    private func copy(_ track: FavoriteTrack) {
        MacPasteboard.copy(favorites.copyText(for: track))
    }
}

/// Says in a few words what Apple Music has for a track.
struct MacAppleMusicStatus: View {
    let level: AppleMusicMatchLevel

    private var color: Color {
        switch level {
        case .exactTrack: return AppTheme.statusPositive
        case .approximateVersion: return AppTheme.warningAmber
        case .searchFallback: return .secondary
        }
    }

    var body: some View {
        Text(level.statusText)
            .foregroundStyle(color)
        .font(.callout)
    }
}
#endif
