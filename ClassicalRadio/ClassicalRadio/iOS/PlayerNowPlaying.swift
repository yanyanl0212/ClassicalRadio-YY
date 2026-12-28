import SwiftUI

/// The name of what is playing and, under it, the track of a station or the notes of an episode.
/// These show in full, or as one line that opens on a tap while the captions have the space.
struct PlayerNowPlaying: View {
    let item: PlaybackItem
    let captionsAreOn: Bool
    /// Called when a track has just been saved.
    let onTrackSaved: () -> Void

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared
    @ObservedObject private var favoriteEpisodes = FavoriteEpisodeStore.shared

    @State private var isTrackOpen = false
    @State private var stationInfo: Subscription?
    @State private var shownNotes: EpisodeNotesPayload?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if item.isLive {
                stationTitle
                if let track = player.shownTrackTitle {
                    if captionsAreOn {
                        foldedTrack(track)
                    } else {
                        openTrack(track)
                    }
                } else {
                    statusLine
                        .frame(minHeight: 36)
                }
            } else {
                let notes = EpisodeNotesPayload.from(playbackItem: item).flatMap { $0.hasNotes ? $0 : nil }
                HStack(spacing: 0) {
                    episodeTitle(foldedNotes: captionsAreOn ? notes : nil)
                    episodeHeartButton
                }
                if let notes, !captionsAreOn {
                    notesPreview(notes)
                }
            }
        }
        .onChange(of: item) { _, _ in
            isTrackOpen = false
        }
        .sheet(item: $stationInfo) { station in
            StationInfoView(station: station)
        }
        .sheet(item: $shownNotes) { notes in
            EpisodeNotesSheetView(payload: notes)
        }
    }

    /// An error takes the place of the line that says what is playing.
    private var statusLine: some View {
        Text(verbatim: player.errorMessage ?? player.nowPlayingLine)
            .font(.subheadline)
            .foregroundStyle(player.errorMessage == nil ? AppTheme.textSecondary : AppTheme.destructive)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Radio

    private var stationTitle: some View {
        HStack(spacing: 6) {
            Text(verbatim: item.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)

            LiveTag()

            Button {
                // Test stations are not among the subscriptions.
                stationInfo = store.subscription(id: item.subscriptionID)
                    ?? Subscription(name: item.title, urlString: item.url.absoluteString, type: .radio)
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 17))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("电台介绍")

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func openTrack(_ track: String) -> some View {
        if player.errorMessage != nil {
            statusLine
        }
        PlayerTrackCard(rawTitle: track, isShown: true) {
            trackHeartButton(track)
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private func foldedTrack(_ track: String) -> some View {
        HStack(spacing: 0) {
            Group {
                if player.errorMessage != nil {
                    statusLine
                } else {
                    trackLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trackHeartButton(track)
        }

        ExpandingPanel(isExpanded: isTrackOpen) {
            PlayerTrackCard(rawTitle: track, isShown: isTrackOpen) {}
        }
    }

    private var trackLine: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) {
                isTrackOpen.toggle()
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
                    .rotationEffect(.degrees(isTrackOpen ? 90 : 0))
                Spacer(minLength: 0)
            }
            .foregroundStyle(AppTheme.textSecondary)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("展开或收起曲目详情")
    }

    private func trackHeartButton(_ track: String) -> some View {
        let isSaved = favorites.isFavorited(rawTitle: track, stationName: item.title)
        return heartButton(isSaved: isSaved, label: isSaved ? "取消收藏当前曲目" : "收藏当前曲目") {
            if favorites.toggleFavorite(rawTitle: track, stationName: item.title) {
                onTrackSaved()
            }
        }
    }

    // MARK: - Podcast

    /// - Parameter foldedNotes: The notes, when a tap on the title is the way to them.
    private func episodeTitle(foldedNotes: EpisodeNotesPayload?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: item.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                if foldedNotes != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }

            if player.errorMessage != nil {
                statusLine
            } else {
                Text(verbatim: showLine)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            shownNotes = foldedNotes
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(foldedNotes == nil ? [] : .isButton)
        .accessibilityHint(foldedNotes == nil ? "" : "打开单集介绍")
    }

    /// The show, and the day the episode came out.
    private var showLine: String {
        guard !player.isBuffering, case .episode(_, _, let episode) = item, let date = episode.formattedDate else {
            return player.nowPlayingLine
        }
        return "\(player.nowPlayingLine) · \(date)"
    }

    private func notesPreview(_ notes: EpisodeNotesPayload) -> some View {
        Button {
            shownNotes = notes
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: notes.previewText)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineSpacing(3)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                Text("展开")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.utilitySlate)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .accessibilityHint("打开单集介绍")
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

