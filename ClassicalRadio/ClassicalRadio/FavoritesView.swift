import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct FavoritesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var copiedTrackID: UUID?
    @State private var isHoveringCloseButton = false

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            macSheetHeader
            Divider()
            favoritesContent
        }
        .frame(minWidth: 500, minHeight: 560)
        .tint(AppTheme.utilitySlate)
        #else
        NavigationStack {
            favoritesContent
                .navigationTitle("收藏的曲目")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                }
        }
        .tint(AppTheme.utilitySlate)
        #endif
    }

    /// 与电台、播客字幕详情窗口完全统一的左上角深海蓝灰关闭按钮
    private var nativeCloseButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isHoveringCloseButton ? AppTheme.textPrimary : AppTheme.utilitySlate)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHoveringCloseButton = $0 }
        #if os(macOS)
        .keyboardShortcut(.cancelAction)
        #endif
        .help("关闭")
        .accessibilityLabel("关闭")
    }

    #if os(macOS)
    private var macSheetHeader: some View {
        HStack {
            nativeCloseButton

            Spacer()

            Text("收藏的曲目")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)

            Spacer()

            Color.clear
                .frame(width: 32, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
    #endif

    private var favoritesContent: some View {
        Group {
            if favorites.tracks.isEmpty {
                ContentUnavailableView {
                    Label("还没有收藏曲目", systemImage: "heart")
                } description: {
                    Text("收听电台时点击播放条或详情页旁的爱心即可收藏")
                }
            } else {
                List {
                    ForEach(favorites.tracks) { track in
                        favoriteRow(for: track)
                            .contextMenu {
                                Button {
                                    openInAppleMusic(track, addToPlaylist: false)
                                } label: {
                                    Label("在 Apple Music 中打开/收藏", systemImage: "arrow.up.right.square")
                                }

                                Button {
                                    retryBroadSearch(track)
                                } label: {
                                    Label("换词重搜（去掉乐章/副标题）", systemImage: "magnifyingglass")
                                }

                                #if os(iOS)
                                Button {
                                    openInAppleMusic(track, addToPlaylist: true)
                                } label: {
                                    Label("加入歌单 \(FavoriteTrackStore.defaultPlaylistName)", systemImage: "music.note.list")
                                }
                                #endif

                                Button {
                                    copyTrack(track)
                                } label: {
                                    Label("复制曲名", systemImage: "doc.on.doc")
                                }

                                Divider()

                                Button(role: .destructive) {
                                    favorites.delete(track)
                                } label: {
                                    Label("删除收藏", systemImage: "trash")
                                }
                            }
                    }
                    .onDelete(perform: favorites.delete)
                }
                #if os(iOS)
                .listStyle(.insetGrouped)
                #else
                .listStyle(.inset)
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func favoriteRow(for track: FavoriteTrack) -> some View {
        let isProcessing = favorites.processingTrackIDs.contains(track.id)
        let level = track.effectiveMatchLevel

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(verbatim: track.rawTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .textSelection(.enabled)

                Spacer(minLength: 6)

                // 右上角极小无底色复制图标
                Button {
                    copyTrack(track)
                } label: {
                    Image(systemName: copiedTrackID == track.id ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(copiedTrackID == track.id ? AppTheme.statusPositive : AppTheme.textSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(copiedTrackID == track.id ? "已复制" : "复制曲名")
                .accessibilityLabel("复制曲名")
            }

            // 「电台 · 日期」与匹配徽标排同一行
            HStack(spacing: 8) {
                Text(verbatim: "\(track.stationName) · \(track.formattedSavedDate)")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                matchLevelBadge(for: track, isProcessing: isProcessing)
            }

            if let matchedTitle = track.matchedTrackName, level != .searchFallback {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: level == .exactTrack ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(level == .exactTrack ? AppTheme.statusPositive : AppTheme.warningAmber)
                        Text(verbatim: [matchedTitle, track.matchedArtistName].compactMap { $0 }.joined(separator: " — "))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(level == .exactTrack ? AppTheme.textPrimary : AppTheme.warningAmber)
                            .lineLimit(2)
                    }

                    if let album = track.matchedCollectionName, !album.isEmpty {
                        Text(verbatim: "专辑：\(album)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            if let note = track.statusNote, !note.isEmpty {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(level == .approximateVersion ? AppTheme.warningAmber : AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 卡片下方仅保留 2 颗短胶囊：「Apple Music ↗」与「换词重搜」
            HStack(spacing: 8) {
                Button {
                    openInAppleMusic(track, addToPlaylist: false)
                } label: {
                    HStack(spacing: 4) {
                        if isProcessing {
                            ProgressView().controlSize(.mini)
                        }
                        Text("Apple Music ↗")
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(AppTheme.utilitySoftBackground))
                    .foregroundStyle(AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
                .disabled(isProcessing)

                Button {
                    retryBroadSearch(track)
                } label: {
                    Text("换词重搜")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
                .disabled(isProcessing)
                .help("去掉乐章/副标题后用「\(TrackTitleCleaner.broadQuery(from: track.rawTitle))」重新匹配")
            }
        }
        .padding(.vertical, 4)
    }

    private func openButtonTitle(for track: FavoriteTrack) -> String {
        if track.status.isMarked {
            return "已在 Apple Music 收藏"
        }
        switch track.effectiveMatchLevel {
        case .exactTrack:
            return "在 Apple Music 打开/收藏"
        case .approximateVersion:
            return "在 Apple Music 核对/收藏"
        case .searchFallback:
            return "在 Apple Music 中搜索"
        }
    }

    private func openInAppleMusic(_ track: FavoriteTrack, addToPlaylist: Bool) {
        Task {
            let result = await favorites.openOrMarkInAppleMusic(trackID: track.id, addToPlaylist: addToPlaylist)
            if !result.didWriteDirectly, let url = result.urlToOpen {
                openURL(url)
            }
        }
    }

    private func retryBroadSearch(_ track: FavoriteTrack) {
        Task {
            _ = await favorites.retryWithBroadQuery(trackID: track.id)
        }
    }

    private func matchLevelBadge(for track: FavoriteTrack, isProcessing: Bool) -> some View {
        let label: String
        let color: Color

        if isProcessing {
            label = "匹配中"
            color = AppTheme.utilitySlate
        } else if track.status.isMarked {
            label = track.status.badgeText
            color = AppTheme.statusPositive
        } else if track.status == .pending && track.matchLevel == nil {
            label = "待匹配"
            color = AppTheme.textSecondary
        } else {
            switch track.effectiveMatchLevel {
            case .exactTrack:
                label = "精准单曲"
                color = AppTheme.statusPositive
            case .approximateVersion:
                label = "专辑近似"
                color = AppTheme.warningAmber
            case .searchFallback:
                label = "仅搜索兜底"
                color = AppTheme.textSecondary
            }
        }

        return HStack(spacing: 4) {
            if isProcessing {
                ProgressView()
                    .controlSize(.mini)
            }
            Text(label)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
        .foregroundStyle(color)
    }

    private func copyTrack(_ track: FavoriteTrack) {
        let text = favorites.copyText(for: track)
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif

        copiedTrackID = track.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedTrackID == track.id {
                copiedTrackID = nil
            }
        }
    }
}
