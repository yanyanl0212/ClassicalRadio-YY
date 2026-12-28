import SwiftUI

/// The bar above the bottom edge: what is playing and play or pause. A tap or a swipe up opens the player page.
struct MiniPlayerBar: View {
    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber
    @ObservedObject private var recorder = RadioRecorder.shared

    /// The kind of subscription the page behind the bar lists. Nil when it lists none.
    var page: SourceType?
    /// Opens the saved tracks page.
    var onShowFavoriteTracks: () -> Void = {}

    private enum PlayerEntry: Identifiable {
        case player
        case captions

        var id: Self { self }
    }

    @State private var playerEntry: PlayerEntry?
    @State private var showingPodcastQueueSheet = false
    @State private var isSwitchBackCollapsed = false

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)

            // Offered on the page of the kind that is not playing: that is where the listener looks for it.
            if let target = known(player.switchBackTarget), page == target.sourceType {
                if isSwitchBackCollapsed {
                    switchBackHandle
                } else {
                    switchBackStrip(to: target)
                }
            }

            if let item = player.currentItem {
                if player.captionsAreOn {
                    captionLine
                }
                nowPlaying(item)
            } else {
                idleContent
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .background(AppTheme.miniPlayerBackground)
        .onChange(of: player.currentItem) { _, item in
            if let item {
                transcriber.selectedLanguage = store.speechLanguage(for: item.subscriptionID)
            }
        }
        .sheet(item: $playerEntry) { entry in
            PlayerView(startsOnCaptions: entry == .captions, onShowFavoriteTracks: onShowFavoriteTracks)
        }
        .sheet(isPresented: $showingPodcastQueueSheet) {
            PodcastQueueAndHistoryView()
        }
        // The player page shows this itself while it is open. A recording can stop after it has been closed.
        .alert("录音", isPresented: Binding(
            get: { recorder.errorMessage != nil && playerEntry == nil },
            set: { if !$0 { recorder.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(recorder.errorMessage ?? "")
        }
    }

    private func nowPlaying(_ item: PlaybackItem) -> some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(AppTheme.textSecondary.opacity(0.35))
                .frame(width: 34, height: 4)

            HStack(spacing: 12) {
                if let cover = player.currentCover {
                    CoverView(cover: cover)
                        .frame(width: CoverView.smallSide, height: CoverView.smallSide)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        if item.isLive {
                            LiveTag()
                        }
                    }
                    Text(verbatim: player.errorMessage ?? player.nowPlayingLine)
                        .font(.caption)
                        .foregroundStyle(player.errorMessage == nil ? AppTheme.textSecondary : AppTheme.destructive)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                PlayPauseButton(diameter: 40)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            playerEntry = .player
        }
        .gesture(
            DragGesture(minimumDistance: 12).onEnded { drag in
                if drag.translation.height < -24 {
                    playerEntry = .player
                }
            }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("打开播放页")
    }

    /// The sentence being spoken. A tap goes straight to all the captions.
    private var captionLine: some View {
        let current = player.displayedCurrentLine

        return Button {
            playerEntry = .captions
        } label: {
            Text(verbatim: current.isEmpty ? player.captionStatus?.text ?? "" : current)
                .font(.footnote.weight(.medium))
                .foregroundStyle(current.isEmpty ? AppTheme.textSecondary : AppTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(AppTheme.utilityCardSoftTint)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开全部字幕")
    }

    @ViewBuilder
    private var idleContent: some View {
        if let target = known(player.lastListened) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("上次在听")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(verbatim: title(of: target))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: detail(of: target))
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // With nothing playing, this is the only way to the queue.
                if !player.podcastQueue.isEmpty {
                    Button {
                        showingPodcastQueueSheet = true
                    } label: {
                        Image(systemName: "list.number")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppTheme.utilitySlate)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放列表")
                }

                Button(actionTitle(of: target)) {
                    player.resume(target)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.surfaceBackground)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(AppTheme.utilitySlate))
                .buttonStyle(.plain)
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "music.note")
                    .foregroundStyle(AppTheme.utilitySlate)
                Text("选择电台或播客单集开始收听")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
            }
            .frame(height: 36)
        }
    }

    /// The way back after a change between radio and podcast. It stays until used or dismissed:
    /// gone on its own, the thing heard before would be hard to find again.
    private func switchBackStrip(to target: ResumeTarget) -> some View {
        HStack(spacing: 10) {
            CoverView(cover: cover(of: target))
                .frame(width: 30, height: 30)

            (Text("上次在听 ") + Text(verbatim: title(of: target)).fontWeight(.semibold))
                .font(.caption)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(actionTitle(of: target)) {
                player.resume(target)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.utilitySlate)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(AppTheme.utilitySoftBackground))
            .buttonStyle(.plain)

            Button {
                withAnimation {
                    isSwitchBackCollapsed = true
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 2)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)
        }
        // It leaves to the left, where the tab then stands.
        .transition(.move(edge: .leading))
    }

    /// The strip put away: a tab on the left edge, floating over the list just above the bar.
    private var switchBackHandle: some View {
        let shape = UnevenRoundedRectangle(bottomTrailingRadius: 12, topTrailingRadius: 12, style: .continuous)
        return Color.clear
            .frame(height: 0)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomLeading) {
                Button {
                    withAnimation {
                        isSwitchBackCollapsed = false
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 22, height: 48)
                        .background(shape.fill(.regularMaterial))
                        .overlay(shape.strokeBorder(AppTheme.borderSubtle, lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上次在听")
                .padding(.bottom, 8)
            }
    }

    /// Nil for a station the user has since removed.
    private func known(_ target: ResumeTarget?) -> ResumeTarget? {
        if case .radio(let station) = target {
            return store.subscription(id: station.id).map(ResumeTarget.radio)
        }
        return target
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
                return "\(entry.podcastName) · 已听完"
            }
            if let position = entry.resumePosition {
                return "\(entry.podcastName) · 停在 \(AudioPlayerManager.formatTime(position))"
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
