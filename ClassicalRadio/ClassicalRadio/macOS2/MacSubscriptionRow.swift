#if os(macOS)
import SwiftUI

/// A station or podcast in its list. Pin and ⓘ show under the pointer, and the menu of a right click has the same.
struct MacSubscriptionRow: View {
    let subscription: Subscription
    /// What a test station is for. A test station is not in the user's list, so it cannot be pinned or deleted.
    var testPurpose: String?
    var layout = MacSubscriptionLayout.rows
    var isSelected = false
    let onSelect: () -> Void

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var covers = PodcastCoverStore.shared
    @Environment(\.macAskToDelete) private var askToDelete

    @State private var isShowingInfo = false

    private var isRadio: Bool { subscription.type == .radio }
    private var isPinned: Bool { subscription.starredAt != nil }
    private var infoTitle: String { isRadio ? "电台介绍" : "节目介绍" }

    private var isCurrent: Bool {
        guard let item = player.currentItem, item.subscriptionID == subscription.id else { return false }
        return item.isLive == isRadio
    }

    var body: some View {
        let isLit = layout == .rows ? isCurrent : isSelected

        MacRow(highlight: isLit ? AppTheme.rowHighlight(for: subscription.type) : nil, action: onSelect) { isHovered in
            HStack(spacing: 12) {
                CoverView(cover: Cover(name: subscription.name, imageURL: covers.url(for: subscription.id)))
                    .frame(width: 40, height: 40)
                    .overlay {
                        if isRadio && isHovered {
                            playOverlay
                        }
                    }
                    // The narrow list has no ⓘ to hang it from.
                    .popover(isPresented: layout == .rows ? .constant(false) : $isShowingInfo, arrowEdge: .trailing) {
                        MacSubscriptionInfo(subscription: subscription)
                    }
                if layout != .covers {
                    MacRowText(
                        title: subscription.name,
                        detail: layout == .rows ? testPurpose ?? detail : "",
                        tint: isCurrent ? AppTheme.primary(for: subscription.type) : nil,
                        titleLines: layout == .rows ? 1 : 2
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: layout == .covers ? .center : .leading)
            .help(layout == .covers ? subscription.name : "")
        } actions: { isHovered in
            if layout == .rows {
                rowActions(isHovered: isHovered)
            } else if layout == .names && isPinned {
                Image(systemName: "pin.fill")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .help("已置顶")
                    .accessibilityLabel("已置顶")
            }
        }
        .contextMenu {
            Button(isRadio ? "播放" : "打开", action: onSelect)
            if testPurpose == nil {
                Button(isPinned ? "取消置顶" : "置顶") {
                    store.toggleStar(subscription)
                }
            }
            Button(infoTitle) {
                isShowingInfo = true
            }
            Button(isRadio ? "复制电台地址" : "复制订阅地址") {
                MacPasteboard.copy(subscription.urlString)
            }
            if testPurpose == nil {
                Divider()
                Button(isRadio ? "删除电台…" : "删除播客…", role: .destructive) {
                    askToDelete(subscription)
                }
            }
        }
    }

    @ViewBuilder
    private func rowActions(isHovered: Bool) -> some View {
        if testPurpose == nil, isPinned || isHovered {
            Button {
                withAnimation {
                    store.toggleStar(subscription)
                }
            } label: {
                if isPinned {
                    Label("已置顶", systemImage: "pin.fill")
                } else {
                    Image(systemName: "pin")
                }
            }
            .help(isPinned ? "取消置顶" : "置顶")
        }

        // Stays in place while hidden: the popover hangs from it, also when the menu opens it.
        Button {
            isShowingInfo = true
        } label: {
            Image(systemName: "info.circle")
        }
        .help(infoTitle)
        .opacity(isHovered || isShowingInfo ? 1 : 0)
        .popover(isPresented: $isShowingInfo, arrowEdge: .trailing) {
            MacSubscriptionInfo(subscription: subscription)
        }

        if isCurrent && isRadio {
            Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                .foregroundStyle(AppTheme.radioPrimary)
        }
    }

    private var playOverlay: some View {
        RoundedRectangle(cornerRadius: 6.4, style: .continuous)
            .fill(.black.opacity(0.5))
            .overlay {
                Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(.white)
            }
    }

    /// What the app knows about it, in plain words. The address is left to the ⓘ.
    private var detail: String {
        if isRadio {
            let info = StationCatalog.info(for: subscription.urlString)
            // Without a choice or a preset the language is only a guess, and is not shown.
            let language = store.unsupportedLanguage(for: subscription.id)
                ?? (subscription.speechLanguage != nil || info != nil
                    ? store.speechLanguage(for: subscription.id).shortLabel : nil)
            return [language, subscription.displayedSummary].compactMap { $0 }.joined(separator: " · ")
        }
        return PodcastInfo.saved(for: subscription.urlString)?.author ?? ""
    }
}
#endif
