import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// 电台「曲目」窗口：曲目参考、收藏、Apple Music 跳转与曲目历史
struct LiveTracksView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var player: AudioPlayerManager
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var copiedTrackFeedback = false
    @State private var copiedHistoryListFeedback = false
    @State private var copiedTrackRowID: UUID?
    /// 独立管理「在 Apple Music 中打开」的加载状态，完全不与本地收藏夹状态联动
    @State private var openingAppleMusicKey: String?
    @State private var showingFavoritesSheet = false
    @State private var isHoveringCloseButton = false

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            macSheetHeader
            Divider()
            tracksContent
        }
        .frame(minWidth: 520, minHeight: 560)
        .tint(AppTheme.utilitySlate)
        .sheet(isPresented: $showingFavoritesSheet) {
            FavoritesView()
        }
        #else
        NavigationStack {
            tracksContent
                .navigationTitle("曲目")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                }
                .sheet(isPresented: $showingFavoritesSheet) {
                    FavoritesView()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
        #endif
    }

    /// 与电台、播客字幕详情窗口完全统一的左上角深海蓝灰关闭按钮
    private var nativeCloseButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 22, weight: .regular))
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

            Text("曲目")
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

    private var tracksContent: some View {
        VStack(spacing: 0) {
            if let item = player.currentItem, item.isLive, let trackInfo = player.liveSubtitle, !trackInfo.isEmpty {
                let isSaved = favorites.isFavorited(rawTitle: trackInfo, stationName: item.title)
                let appleMusicKey = "current|\(item.title)|\(trackInfo)"
                let isOpeningAM = openingAppleMusicKey == appleMusicKey

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "music.note.list")
                            .font(.caption)
                            .foregroundStyle(AppTheme.utilitySlate)
                        Text("曲目参考")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.utilitySlate)
                        Spacer()
                        Text("涉及人名/外文曲名以曲目信息为准")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Text(verbatim: trackInfo)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .textSelection(.enabled)
                        .lineLimit(2)

                    // 收藏当前曲目 & 独立唤起 Apple Music（两者完全解耦，互不联动）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            // 1. 仅操作本地「收藏当前曲目」（未收藏深海蓝灰 #2B3A55，已收藏柔和心形红 #E05A5A）
                            Button {
                                favorites.toggleFavorite(rawTitle: trackInfo, stationName: item.title)
                            } label: {
                                Label(
                                    isSaved ? "已收藏当前曲目" : "收藏当前曲目",
                                    systemImage: isSaved ? "heart.fill" : "heart"
                                )
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(isSaved ? AppTheme.favoriteSoftBackground : AppTheme.utilitySoftBackground)
                                )
                                .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)
                            .help(isSaved ? "已收藏当前曲目到本地清单，点击取消" : "收藏当前曲目到本地清单")

                            // 2. 独立打开 Apple Music（统一深海蓝灰 #2B3A55，不常驻显示红色）
                            Button {
                                openInAppleMusicDecoupled(rawTitle: trackInfo, key: appleMusicKey)
                            } label: {
                                HStack(spacing: 4) {
                                    if isOpeningAM {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "arrow.up.right.square")
                                    }
                                    Text("在 Apple Music 中打开")
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                                .foregroundStyle(AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)
                            .disabled(isOpeningAM)
                            .help("直接匹配并打开 Apple Music（不影响本 App 内的收藏状态）")

                            // 3. 复制曲名
                            Button {
                                copyTrackInfo("\(trackInfo) — \(item.title)")
                            } label: {
                                Label(
                                    copiedTrackFeedback ? "已复制" : "复制曲名",
                                    systemImage: copiedTrackFeedback ? "checkmark" : "doc.on.doc"
                                )
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(copiedTrackFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                                )
                                .foregroundStyle(copiedTrackFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                            }
                            .buttonStyle(.plain)

                            // 4. 查看收藏曲目列表（统一深海蓝灰 #2B3A55）
                            Button {
                                showingFavoritesSheet = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: favorites.tracks.isEmpty ? "heart.text.square" : "heart.text.square.fill")
                                        .foregroundStyle(AppTheme.utilitySlate)
                                    Text(favorites.tracks.isEmpty ? "收藏曲目" : "收藏曲目(\(favorites.tracks.count))")
                                        .foregroundStyle(AppTheme.utilitySlate)
                                }
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(AppTheme.utilitySoftBackground))
                            }
                            .buttonStyle(.plain)
                            .help("查看收藏曲目列表")
                        }
                    }

                    Text("「在 Apple Music 中打开」与本地「收藏当前曲目」相互独立，跳转后可在 Apple Music 手动收藏")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(AppTheme.utilityCardSoftTint)

                Divider()
            }

            trackHistoryList
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 曲目历史（仅展示 ICY / timedMetadata 推送曲目，收藏与打开 Apple Music 完全解耦）
    private var trackHistoryList: some View {
        let tracks = player.trackHistory

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(tracks.isEmpty ? "电台推送曲目记录" : "已播放曲目 · 共 \(tracks.count) 首")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)

                Spacer()

                if !tracks.isEmpty {
                    Button {
                        copyHistoryListText(player.copyTrackHistoryToClipboard())
                    } label: {
                        Label(
                            copiedHistoryListFeedback ? "已复制" : "复制列表",
                            systemImage: copiedHistoryListFeedback ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(copiedHistoryListFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(copiedHistoryListFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            if tracks.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "music.note.list")
                        .font(.title3)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("暂无曲目记录")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("电台推送新的正在播放曲目后，会自动记录时间戳与电台来源。")
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(tracks) { entry in
                    liveTrackHistoryRow(entry)
                        .padding(.vertical, 4)
                }
                .listStyle(.plain)
            }
        }
    }

    private func liveTrackHistoryRow(_ entry: TrackHistoryEntry) -> some View {
        let isSaved = favorites.isFavorited(rawTitle: entry.title, stationName: entry.stationName)
        let rowAMKey = "history|\(entry.id.uuidString)"
        let isOpeningAM = openingAppleMusicKey == rowAMKey
        let isCopied = copiedTrackRowID == entry.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(entry.formattedTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                HStack(spacing: 3) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 9))
                    Text(verbatim: entry.stationName)
                        .lineLimit(1)
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(AppTheme.neutralChipBackground))

                Spacer()
            }

            Text(verbatim: entry.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.textPrimary)
                .textSelection(.enabled)
                .multilineTextAlignment(.leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // 1. 仅操作本地曲目收藏（未收藏深海蓝灰 #2B3A55，已收藏柔和心形红 #E05A5A）
                    Button {
                        favorites.toggleFavorite(rawTitle: entry.title, stationName: entry.stationName)
                    } label: {
                        Label(
                            isSaved ? "已收藏曲目" : "收藏曲目",
                            systemImage: isSaved ? "heart.fill" : "heart"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(isSaved ? AppTheme.favoriteSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(isSaved ? AppTheme.favoriteRed : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)

                    // 2. 独立在 Apple Music 打开（统一深海蓝灰 #2B3A55，不常驻显示红色）
                    Button {
                        openInAppleMusicDecoupled(rawTitle: entry.title, key: rowAMKey)
                    } label: {
                        HStack(spacing: 4) {
                            if isOpeningAM {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.up.right.square")
                            }
                            Text("在 Apple Music 打开")
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AppTheme.utilitySoftBackground))
                        .foregroundStyle(AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                    .disabled(isOpeningAM)

                    // 3. 复制曲名
                    Button {
                        copyTrackHistoryRow(entry)
                    } label: {
                        Label(
                            isCopied ? "已复制" : "复制曲名",
                            systemImage: isCopied ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(isCopied ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(isCopied ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func openInAppleMusicDecoupled(rawTitle: String, key: String) {
        guard openingAppleMusicKey != key else { return }
        openingAppleMusicKey = key
        Task {
            let url = await favorites.resolveAppleMusicURLWithoutSaving(rawTitle: rawTitle)
            await MainActor.run {
                if openingAppleMusicKey == key {
                    openingAppleMusicKey = nil
                }
                if let url {
                    openURL(url)
                }
            }
        }
    }

    private func copyTrackInfo(_ text: String) {
        guard !text.isEmpty else { return }
        writeToClipboard(text)
        copiedTrackFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            copiedTrackFeedback = false
        }
    }

    private func copyTrackHistoryRow(_ entry: TrackHistoryEntry) {
        writeToClipboard("\(entry.title) — \(entry.stationName)")
        copiedTrackRowID = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedTrackRowID == entry.id {
                copiedTrackRowID = nil
            }
        }
    }

    private func copyHistoryListText(_ text: String) {
        guard !text.isEmpty else { return }
        writeToClipboard(text)
        copiedHistoryListFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            copiedHistoryListFeedback = false
        }
    }

    private func writeToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
