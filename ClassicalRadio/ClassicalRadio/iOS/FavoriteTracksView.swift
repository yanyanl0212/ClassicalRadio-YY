import SwiftUI
import UIKit

/// 收藏曲目窗口（从「曲目」页打开）
struct FavoriteTracksView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isHoveringCloseButton = false

    var body: some View {
        NavigationStack {
            FavoriteTracksList()
                .navigationTitle("已收藏曲目")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        AppleMusicBadge(size: 26)
                    }
                }
        }
        .tint(AppTheme.utilitySlate)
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
        .help("关闭")
        .accessibilityLabel("关闭")
    }
}

/// Marks a button that leaves for Apple Music. Drawn here, it is not Apple's own artwork.
struct AppleMusicBadge: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.984, green: 0.361, blue: 0.455), Color(red: 0.980, green: 0.137, blue: 0.231)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("Apple Music")
    }
}

/// 收藏曲目列表，「我的」页和收藏曲目窗口共用
struct FavoriteTracksList: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var favorites = FavoriteTrackStore.shared

    @State private var copiedTrackID: UUID?
    @State private var pickerTrack: FavoriteTrack?

    var body: some View {
        favoritesContent
            .sheet(item: $pickerTrack) { track in
                AppleMusicDestinationSheet(track: track)
            }
            .task {
                await favorites.matchPendingTracksIfNeeded()
            }
    }

    private var favoritesContent: some View {
        Group {
            if favorites.tracks.isEmpty {
                ContentUnavailableView {
                    Label("还没有收藏曲目", systemImage: "heart")
                } description: {
                    Text("听电台时点曲目旁边的红心，就收藏到这里。")
                }
            } else {
                List {
                    Section {
                        ForEach(favorites.tracks) { track in
                            favoriteRow(for: track)
                                .contextMenu {
                                    if track.effectiveMatchLevel == .exactTrack {
                                        Button {
                                            pickerTrack = track
                                        } label: {
                                            Label("加入 Apple Music", systemImage: "plus.circle")
                                        }
                                    }

                                    Button {
                                        openInAppleMusic(track)
                                    } label: {
                                        Label("去 Apple Music 看", systemImage: "arrow.up.right.square")
                                    }

                                    if !track.status.isMarked {
                                        Button {
                                            retrySimplifiedSearch(track)
                                        } label: {
                                            Label("再找一次", systemImage: "magnifyingglass")
                                        }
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
                        Text("「加入 Apple Music」只写入 Apple Music 资料库或所选歌单，不会点亮「喜爱」红心；需要点红心请点「去 Apple Music 看」前往操作。")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func favoriteRow(for track: FavoriteTrack) -> some View {
        let isProcessing = favorites.processingTrackIDs.contains(track.id)
        let level = track.effectiveMatchLevel
        let isPending = track.status == .pending && track.matchLevel == nil

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                CoverView(cover: Cover(name: track.stationName, imageURL: track.artworkURL))
                    .frame(width: CoverView.smallSide, height: CoverView.smallSide)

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

            if isProcessing {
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
                if isProcessing {
                    actionChip(title: "去 Apple Music 看", isDisabled: true) {}
                } else if isPending {
                    actionChip(title: "去 Apple Music 搜") {
                        openInAppleMusic(track)
                    }
                    actionChip(title: "重试", systemImage: "arrow.clockwise", isPrimary: false, isDisabled: false) {
                        Task { await favorites.matchTrackInBackground(trackID: track.id, useBroadQueryOnly: false) }
                    }
                } else if track.status.isMarked {
                    actionChip(title: "已加入", systemImage: "checkmark", isPrimary: false, isDisabled: false) {
                        pickerTrack = track
                    }
                    actionChip(title: "去 Apple Music 看") {
                        openInAppleMusic(track)
                    }
                } else {
                    switch level {
                    case .exactTrack:
                        actionChip(title: "加入 Apple Music", isPrimary: true) {
                            pickerTrack = track
                        }
                        actionChip(title: "去 Apple Music 看") {
                            openInAppleMusic(track)
                        }
                    case .approximateVersion:
                        actionChip(title: "核对版本", systemImage: "arrow.up.right.square", isPrimary: false, isDisabled: false) {
                            openInAppleMusic(track)
                        }
                        actionChip(title: "再找一次", systemImage: "magnifyingglass") {
                            retrySimplifiedSearch(track)
                        }
                    case .searchFallback:
                        actionChip(title: "去 Apple Music 搜") {
                            openInAppleMusic(track)
                        }
                        actionChip(title: "再找一次", systemImage: "magnifyingglass") {
                            retrySimplifiedSearch(track)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// Without `systemImage` the button leaves for Apple Music and shows its badge.
    private func actionChip(
        title: String,
        systemImage: String? = nil,
        isPrimary: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                } else {
                    AppleMusicBadge(size: 15)
                }
                Text(title)
            }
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

        if isProcessing {
            label = "正在找"
            color = AppTheme.utilitySlate
        } else if track.status == .pending && track.matchLevel == nil {
            label = "正在找"
            color = AppTheme.textSecondary
        } else if track.status.isMarked {
            label = "已加入"
            color = AppTheme.statusPositive
        } else {
            switch track.effectiveMatchLevel {
            case .exactTrack:
                label = "找到了"
                color = AppTheme.statusPositive
            case .approximateVersion:
                label = "版本近似"
                color = AppTheme.warningAmber
            case .searchFallback:
                label = "没找到"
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
        UIPasteboard.general.string = text

        copiedTrackID = track.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedTrackID == track.id {
                copiedTrackID = nil
            }
        }
    }
}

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
