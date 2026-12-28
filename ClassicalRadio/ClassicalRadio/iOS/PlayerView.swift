import SwiftUI

/// The full-screen player. The mini bar opens it, a swipe down puts it away.
struct PlayerView: View {
    /// Opens the saved tracks page.
    let onShowFavoriteTracks: () -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var transcriber = AudioPlayerManager.shared.transcriber

    @State private var isShowingCaptions: Bool
    @State private var isShowingSavedHint = false
    @State private var savedHintTimer: Task<Void, Never>?

    init(startsOnCaptions: Bool, onShowFavoriteTracks: @escaping () -> Void) {
        self.onShowFavoriteTracks = onShowFavoriteTracks
        _isShowingCaptions = State(initialValue: startsOnCaptions)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let item = player.currentItem, let cover = player.currentCover {
                topBar(for: item)

                CoverView(cover: cover)
                    .frame(minWidth: 110, maxWidth: 260, minHeight: 110, maxHeight: 260)
                    // The cover gives way, so the text and buttons keep their size on a small screen.
                    .layoutPriority(1)
                    .padding(.vertical, 12)

                PlayerNowPlaying(item: item, onTrackSaved: showSavedHint)
                    .fixedSize(horizontal: false, vertical: true)

                if !item.isLive {
                    PlaybackProgress()
                        .padding(.top, 10)
                }

                captionArea

                PlayerControls(item: item)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .background(AppTheme.miniPlayerBackground)
        .overlay(alignment: .top) {
            if isShowingSavedHint {
                savedHint
            }
        }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isShowingCaptions) {
            CaptionsPage()
        }
        .onChange(of: player.currentItem == nil) { _, isEmpty in
            if isEmpty {
                dismiss()
            }
        }
    }

    private func topBar(for item: PlaybackItem) -> some View {
        ZStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起")

                Spacer()

                AudioRoutePickerButton(avPlayer: player.activeAVPlayer)
                    .frame(width: 24, height: 24)
                    .frame(width: 44, height: 44)
            }

            if item.isLive {
                liveBadge
            }
        }
        .padding(.horizontal, -10)
        .padding(.top, 14)
    }

    private var liveBadge: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(Color.white)
                .frame(width: 5, height: 5)
            Text("LIVE")
                .font(.system(size: 9, weight: .bold))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(AppTheme.liveBadge))
        .foregroundStyle(.white)
    }

    /// The space between the name and the buttons. Captions show here while they are on.
    private var captionArea: some View {
        VStack {
            if player.captionsAreOn {
                CaptionBlock()
                    .fixedSize(horizontal: false, vertical: true)
                    .onTapGesture {
                        isShowingCaptions = true
                    }
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 10)
    }

    /// Tells where a saved track went. Without it, the way to Apple Music is hard to find.
    private var savedHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "heart.fill")
                .foregroundStyle(AppTheme.favoriteRed)
            Text("已收藏，在「我的 - 收藏曲目」里可以看到")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button("去看看") {
                dismiss()
                onShowFavoriteTracks()
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)
        }
        .font(.caption)
        .foregroundStyle(AppTheme.surfaceBackground)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppTheme.utilitySlate))
        .padding(.horizontal, 12)
        .padding(.top, 64)
        .transition(.opacity)
    }

    private func showSavedHint() {
        savedHintTimer?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            isShowingSavedHint = true
        }
        savedHintTimer = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                isShowingSavedHint = false
            }
        }
    }
}
