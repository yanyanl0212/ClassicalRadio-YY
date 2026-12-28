import SwiftUI
import UIKit

/// The track a station is playing: its full name, copy, and the way to Apple Music.
struct PlayerTrackCard<Accessory: View>: View {
    let rawTitle: String
    /// The card stays in the view tree while closed, and must not search then.
    let isShown: Bool
    /// Sits before the copy button.
    @ViewBuilder let accessory: Accessory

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

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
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
                .padding(.trailing, 10)

                accessory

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
            HStack(spacing: 8) {
                switch lookup.level {
                case .exactTrack:
                    Label(lookup.level.statusText, systemImage: "checkmark")
                        .foregroundStyle(AppTheme.statusPositive)
                case .approximateVersion:
                    Label(lookup.level.statusText, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.warningAmber)
                case .searchFallback:
                    Text(lookup.level.statusText)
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
                .accessibilityLabel(lookup.level.openActionTitle)

                if lookup.needsMatchNote {
                    matchNoteButton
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

    private var matchNoteButton: some View {
        Button {
            isExplainingMatch = true
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppleMusicLookup.matchNoteTitle)
        .popover(isPresented: $isExplainingMatch, arrowEdge: .top) {
            Text(AppleMusicLookup.matchNote)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(width: 260)
                .presentationCompactAdaptation(.popover)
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
