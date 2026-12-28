import SwiftUI
import UIKit

/// The name of what is playing, the line under it, and the details that open in place.
struct PlayerNowPlaying: View {
    let item: PlaybackItem
    /// Called when a track has just been saved.
    let onTrackSaved: () -> Void

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared

    @State private var isDetailExpanded = false
    @State private var stationInfo: Subscription?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if item.isLive {
                stationTitle
                HStack(spacing: 0) {
                    trackLine
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trackHeartButton
                }
                if let track = player.shownTrackTitle {
                    ExpandingPanel(isExpanded: isDetailExpanded) {
                        InlineTrackCard(rawTitle: track, isShown: isDetailExpanded)
                    }
                }
            } else {
                HStack(spacing: 0) {
                    episodeTitle
                    episodeHeartButton
                }
                if item.episodeID != nil {
                    ExpandingPanel(isExpanded: isDetailExpanded) {
                        InlineEpisodeNotesCard(item: item)
                    }
                }
            }
        }
        .onChange(of: item) { _, _ in
            isDetailExpanded = false
        }
        .sheet(item: $stationInfo) { station in
            StationInfoView(station: station)
        }
    }

    // MARK: - Radio

    private var stationTitle: some View {
        HStack(spacing: 2) {
            Text(verbatim: item.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)

            Button {
                // Test stations are not among the subscriptions.
                stationInfo = store.subscription(id: item.subscriptionID)
                    ?? Subscription(name: item.title, urlString: item.url.absoluteString, type: .radio)
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 17))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("电台介绍")

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var trackLine: some View {
        if let error = player.errorMessage {
            Text(error)
                .font(.subheadline)
                .foregroundStyle(AppTheme.destructive)
                .lineLimit(2)
        } else if player.shownTrackTitle != nil {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isDetailExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "music.note")
                        .font(.system(size: 12, weight: .semibold))
                    Text(verbatim: player.nowPlayingLine)
                        .font(.subheadline)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(isDetailExpanded ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(AppTheme.textSecondary)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("展开或收起曲目详情")
        } else {
            Text(player.nowPlayingLine)
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .frame(minHeight: 36)
        }
    }

    @ViewBuilder
    private var trackHeartButton: some View {
        if let track = player.shownTrackTitle {
            let isSaved = favorites.isFavorited(rawTitle: track, stationName: item.title)
            heartButton(isSaved: isSaved, label: isSaved ? "取消收藏当前曲目" : "收藏当前曲目") {
                if favorites.toggleFavorite(rawTitle: track, stationName: item.title) {
                    onTrackSaved()
                }
            }
        }
    }

    // MARK: - Podcast

    private var episodeTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: item.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                if item.episodeID != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .rotationEffect(.degrees(isDetailExpanded ? 90 : 0))
                }
            }

            if let error = player.errorMessage {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.destructive)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(player.nowPlayingLine)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            guard item.episodeID != nil else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                isDetailExpanded.toggle()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("展开或收起单集介绍")
    }

    @ViewBuilder
    private var episodeHeartButton: some View {
        if case .episode(let subscriptionID, let podcastName, let episode) = item {
            let isSaved = favoriteEpisodes.isFavorited(subscriptionID: subscriptionID, episodeID: episode.id)
            heartButton(isSaved: isSaved, label: isSaved ? "取消收藏单集" : "收藏单集") {
                favoriteEpisodes.toggleFavorite(
                    subscriptionID: subscriptionID,
                    podcastName: podcastName,
                    episode: episode
                )
            }
        }
    }

    private func heartButton(isSaved: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .font(.system(size: 20))
                .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 原地展开的曲目详情：全名、复制、去 Apple Music
private struct InlineTrackCard: View {
    let rawTitle: String
    /// The card stays in the view tree while closed, and must not search then.
    let isShown: Bool

    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @State private var isCopied = false
    /// Set when the search ran without an answer worth keeping, such as with no network.
    @State private var unkeptLookup: AppleMusicLookup?

    private var lookup: AppleMusicLookup? {
        favorites.appleMusicLookup(for: rawTitle) ?? unkeptLookup
    }

    var body: some View {
        let track = TrackTitleParts(rawTitle)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    if let artist = track.artist {
                        Text(verbatim: artist)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                // Apple Music does not find every track. The name is then needed for a search by hand.
                Button(action: copy) {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCopied ? "已复制" : "复制曲名")
            }

            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)

            appleMusicRow
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.utilitySoftBackground))
        .task(id: "\(isShown)|\(rawTitle)") {
            unkeptLookup = nil
            guard isShown else { return }
            unkeptLookup = await favorites.lookUpInAppleMusic(rawTitle: rawTitle)
        }
    }

    /// Says what Apple Music has before the user leaves for it.
    @ViewBuilder
    private var appleMusicRow: some View {
        if let lookup {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    switch lookup.level {
                    case .exactTrack:
                        Label("Apple Music 里找到了", systemImage: "checkmark")
                            .foregroundStyle(AppTheme.statusPositive)
                    case .approximateVersion:
                        Label("找到的版本可能不同", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warningAmber)
                    case .searchFallback:
                        Text("Apple Music 里没找到")
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Spacer(minLength: 4)

                    Button {
                        if let url = lookup.url {
                            openURL(url)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if lookup.level == .searchFallback {
                                Image(systemName: "magnifyingglass")
                                Text("去搜")
                            } else {
                                AppleMusicBadge(size: 15)
                                Text("去看")
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppTheme.surfaceBackground))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(lookup.level == .searchFallback ? "去 Apple Music 搜" : "去 Apple Music 看")
                }

                // Only a doubtful match needs its name: the user decides from it whether to go.
                if lookup.level == .approximateVersion, let matched = lookup.matchedTitle {
                    Text(verbatim: matched)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            .font(.caption)
        } else {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在 Apple Music 里找…")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .frame(minHeight: 27)
        }
    }

    private func copy() {
        UIPasteboard.general.string = rawTitle
        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            isCopied = false
        }
    }
}

/// Opens in place by growing in height. The content stays in the view tree, so it does not slide in.
private struct ExpandingPanel<Content: View>: View {
    let isExpanded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.top, 8)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: isExpanded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(isExpanded ? 1 : 0)
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
    }
}

/// A separate view, so the notes are not parsed again each time the playback time changes.
private struct InlineEpisodeNotesCard: View {
    let item: PlaybackItem

    @State private var isNotesCopied = false

    var body: some View {
        let payload = EpisodeNotesPayload.from(playbackItem: item)

        return VStack(alignment: .leading, spacing: 6) {
            if let payload, payload.hasNotes {
                ScrollView {
                    Text(payload.attributedNotes)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 160)

                HStack {
                    if !payload.metadataLine.isEmpty {
                        Text(verbatim: payload.metadataLine)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        UIPasteboard.general.string = payload.copyableText
                        isNotesCopied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            isNotesCopied = false
                        }
                    } label: {
                        Label(isNotesCopied ? "已复制" : "复制介绍", systemImage: isNotesCopied ? "checkmark" : "doc.on.doc")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(isNotesCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("暂无单集介绍")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.utilitySoftBackground)
        )
    }
}
