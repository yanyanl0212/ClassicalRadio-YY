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
    #if os(iOS)
    @State private var pickerTrack: FavoriteTrack?
    #endif

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            macSheetHeader
            Divider()
            favoritesContent
        }
        .frame(minWidth: 500, minHeight: 560)
        .tint(AppTheme.utilitySlate)
        .onAppear {
            favorites.matchPendingTracksIfNeeded()
        }
        #else
        NavigationStack {
            favoritesContent
                .navigationTitle("已收藏曲目")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        appleMusicBadgeIcon
                    }
                }
                .sheet(item: $pickerTrack) { track in
                    AppleMusicDestinationSheet(track: track)
                }
        }
        .tint(AppTheme.utilitySlate)
        .onAppear {
            favorites.matchPendingTracksIfNeeded()
        }
        #endif
    }

    private var appleMusicBadgeIcon: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.984, green: 0.361, blue: 0.455), Color(red: 0.980, green: 0.137, blue: 0.231)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 26, height: 26)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("Apple Music")
            .help("对接 Apple Music")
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

            Text("已收藏曲目")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)

            Spacer()

            appleMusicBadgeIcon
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
                    Text("收听电台时，点击底部播放栏或「曲目参考」旁的爱心按钮，即可收藏当前曲目并自动检索 Apple Music。")
                }
            } else {
                List {
                    Section {
                        ForEach(favorites.tracks) { track in
                            favoriteRow(for: track)
                                .contextMenu {
                                    #if os(iOS)
                                    Button {
                                        pickerTrack = track
                                    } label: {
                                        Label("加入资料库 / 歌单", systemImage: "plus.circle")
                                    }
                                    #endif

                                    Button {
                                        openInAppleMusic(track)
                                    } label: {
                                        Label("打开", systemImage: "arrow.up.right.square")
                                    }

                                    Button {
                                        retrySimplifiedSearch(track)
                                    } label: {
                                        Label("简化重搜（去掉乐章/副标题）", systemImage: "magnifyingglass")
                                    }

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
                    } footer: {
                        Text("「加入资料库 / 歌单」只写入 Apple Music 资料库或所选歌单，不会点亮「喜爱」红心；需要点红心请点「打开」前往操作。")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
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
        let isPendingInitial = track.status == .pending && track.matchLevel == nil

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .top, spacing: 4) {
                        Text(verbatim: track.rawTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .textSelection(.enabled)

                        Button {
                            copyTrack(track)
                        } label: {
                            Image(systemName: copiedTrackID == track.id ? "checkmark" : "doc.on.doc")
                                .font(.caption)
                                .foregroundStyle(copiedTrackID == track.id ? AppTheme.statusPositive : AppTheme.textSecondary)
                                .frame(width: 24, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("复制曲名")
                        .accessibilityLabel("复制曲名")
                    }

                    Text(verbatim: "\(track.stationName) · \(track.formattedSavedDate)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Spacer(minLength: 6)

                matchLevelBadge(for: track, isProcessing: isProcessing)
            }

            if isProcessing || isPendingInitial {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(AppTheme.utilitySlate)
            } else if let matchedTitle = track.matchedTrackName, level != .searchFallback {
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

            if let note = track.statusNote, !note.isEmpty, !isProcessing {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(level == .approximateVersion ? AppTheme.warningAmber : AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                if isProcessing || isPendingInitial {
                    actionChip(title: "打开", systemImage: "arrow.up.right.square", isPrimary: false, isDisabled: true) {}
                } else if track.status.isMarked {
                    #if os(iOS)
                    actionChip(title: "已加入", systemImage: "checkmark", isPrimary: false, isDisabled: false) {
                        pickerTrack = track
                    }
                    #endif
                    actionChip(title: "打开", systemImage: "arrow.up.right.square", isPrimary: false, isDisabled: false) {
                        openInAppleMusic(track)
                    }
                } else {
                    switch level {
                    case .exactTrack:
                        #if os(iOS)
                        actionChip(title: "加入资料库 / 歌单", systemImage: "plus", isPrimary: true, isDisabled: false) {
                            pickerTrack = track
                        }
                        #endif
                        actionChip(title: "打开", systemImage: "arrow.up.right.square", isPrimary: false, isDisabled: false) {
                            openInAppleMusic(track)
                        }
                    case .approximateVersion:
                        actionChip(title: "核对版本", systemImage: "arrow.up.right.square", isPrimary: false, isDisabled: false) {
                            openInAppleMusic(track)
                        }
                        actionChip(title: "简化重搜", systemImage: "magnifyingglass", isPrimary: false, isDisabled: false) {
                            retrySimplifiedSearch(track)
                        }
                    case .searchFallback:
                        actionChip(title: "手动搜索", systemImage: "arrow.up.right.square", isPrimary: false, isDisabled: false) {
                            openInAppleMusic(track)
                        }
                        actionChip(title: "简化重搜", systemImage: "magnifyingglass", isPrimary: false, isDisabled: false) {
                            retrySimplifiedSearch(track)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func actionChip(
        title: String,
        systemImage: String,
        isPrimary: Bool,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(isPrimary ? AppTheme.utilitySlate : AppTheme.utilitySoftBackground)
                )
                .foregroundStyle(isPrimary ? AppTheme.surfaceBackground : AppTheme.utilitySlate)
                .opacity(isDisabled ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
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

    private func retrySimplifiedSearch(_ track: FavoriteTrack) {
        Task {
            await favorites.matchTrackInBackground(trackID: track.id, useBroadQueryOnly: true)
        }
    }

    private func matchLevelBadge(for track: FavoriteTrack, isProcessing: Bool) -> some View {
        let label: String
        let color: Color

        if isProcessing || (track.status == .pending && track.matchLevel == nil) {
            label = "匹配中"
            color = AppTheme.utilitySlate
        } else if track.status.isMarked {
            label = "已加入"
            color = AppTheme.statusPositive
        } else {
            switch track.effectiveMatchLevel {
            case .exactTrack:
                label = "已匹配"
                color = AppTheme.statusPositive
            case .approximateVersion:
                label = "版本近似"
                color = AppTheme.warningAmber
            case .searchFallback:
                label = "未找到"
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

#if os(iOS)
private struct AppleMusicDestinationSheet: View {
    let track: FavoriteTrack

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var playlists: [AppleMusicPlaylistSummary] = []
    @State private var isLoading = true
    @State private var isWriting = false
    @State private var errorMessage: String?
    @State private var resultMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: track.matchedTrackName ?? track.rawTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        if let artist = track.matchedArtistName, !artist.isEmpty {
                            Text(verbatim: artist)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let resultMessage {
                    Section {
                        Label(resultMessage, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.statusPositive)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(AppTheme.destructive)
                    }
                }

                Section("添加到") {
                    Button {
                        performAdd(playlistID: nil)
                    } label: {
                        HStack {
                            Label("总资料库", systemImage: "music.note.house")
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            if isWriting {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(isWriting)
                }

                Section("已有歌单") {
                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在读取歌单...")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    } else if playlists.isEmpty {
                        Text("暂无可选歌单")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    } else {
                        ForEach(playlists) { playlist in
                            Button {
                                performAdd(playlistID: playlist.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: playlist.name)
                                        .font(.subheadline)
                                        .foregroundStyle(AppTheme.textPrimary)
                                    if let desc = playlist.description, !desc.isEmpty {
                                        Text(verbatim: desc)
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .disabled(isWriting)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("选择添加位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadPlaylists()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
    }

    private func loadPlaylists() async {
        isLoading = true
        errorMessage = nil
        switch await favorites.loadUserPlaylists() {
        case .success(let items):
            playlists = items
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func performAdd(playlistID: String?) {
        isWriting = true
        errorMessage = nil
        resultMessage = nil
        Task {
            let outcome = await favorites.addTrackToAppleMusic(trackID: track.id, playlistID: playlistID)
            isWriting = false
            if outcome.success {
                resultMessage = outcome.message
                try? await Task.sleep(for: .milliseconds(700))
                dismiss()
            } else {
                errorMessage = outcome.message
            }
        }
    }
}
#endif
