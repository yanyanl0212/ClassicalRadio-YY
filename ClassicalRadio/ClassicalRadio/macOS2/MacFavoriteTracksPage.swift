#if os(macOS)
import SwiftUI

/// The saved tracks, each with what Apple Music has for it.
struct MacFavoriteTracksPage: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    var body: some View {
        Group {
            if favorites.tracks.isEmpty {
                ContentUnavailableView {
                    Label("还没有收藏曲目", systemImage: "heart")
                } description: {
                    Text("听电台时点曲目旁边的红心，就收藏到这里。")
                }
            } else {
                List(favorites.tracks, rowContent: row)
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

        return MacRow { _ in
            HStack(spacing: 12) {
                CoverTileView(tile: CoverTile(name: track.stationName))
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                MacRowText(
                    title: parts.title,
                    detail: [parts.artist, track.stationName, track.formattedSavedDate]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                )
            }
        } actions: { isHovered in
            if isHovered {
                Button(track.effectiveMatchLevel == .searchFallback ? "去 Apple Music 搜" : "去 Apple Music 看") {
                    openInAppleMusic(track)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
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
            Button("去 Apple Music 看") {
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

    var body: some View {
        Group {
            switch level {
            case .exactTrack:
                Text("Apple Music 里找到了")
                    .foregroundStyle(AppTheme.statusPositive)
            case .approximateVersion:
                Text("找到的版本可能不同")
                    .foregroundStyle(AppTheme.warningAmber)
            case .searchFallback:
                Text("Apple Music 里没找到")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }
}
#endif
