import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct PodcastEpisodesView: View {
    let subscription: Subscription

    @EnvironmentObject private var player: AudioPlayerManager
    @EnvironmentObject private var store: SubscriptionStore
    #if os(iOS)
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var favorites = FavoriteEpisodeStore.shared
    @ObservedObject private var downloads = PodcastDownloadStore.shared
    @ObservedObject private var covers = PodcastCoverStore.shared
    @State private var pendingDeletion: Subscription?
    @State private var downloadToDelete: Episode?
    #endif

    @State private var episodes: [Episode] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    /// 独立的单集介绍弹窗状态，点击查看介绍不会影响当前播放、实时字幕任务或字幕历史
    @State private var activeEpisodeNotes: EpisodeNotesPayload?
    @State private var showingQueueSheet = false

    #if os(iOS)
    private let playSymbol = "play.circle.fill"
    private let playSymbolSize: CGFloat = 36
    #else
    private let playSymbol = "play.circle"
    private let playSymbolSize: CGFloat = 24
    #endif

    var body: some View {
        Group {
            if isLoading && episodes.isEmpty {
                ProgressView("正在加载分集...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, episodes.isEmpty {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") {
                        Task { await loadEpisodes() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if episodes.isEmpty {
                ContentUnavailableView {
                    Label("暂无单集", systemImage: "tray")
                } description: {
                    Text("下拉刷新以重新获取该播客的音频单集。")
                }
            } else {
                episodeList
            }
        }
        .navigationTitle(subscription.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        #endif
        #if os(macOS)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                PodcastQueueToolbarButton {
                    showingQueueSheet = true
                }
            }
            ToolbarItem(placement: .automatic) {
                SleepTimerMenuButton()
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await loadEpisodes() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(AppTheme.utilitySlate)
                }
                .buttonStyle(.plain)
                .tint(AppTheme.utilitySlate)
                .disabled(isLoading)
                .help("刷新单集列表")
                .accessibilityLabel("刷新单集")
            }
        }
        #endif
        .refreshable {
            await loadEpisodes()
        }
        .task {
            if episodes.isEmpty {
                await loadEpisodes()
            }
        }
        .sheet(item: $activeEpisodeNotes) { payload in
            EpisodeNotesSheetView(payload: payload)
        }
        .sheet(isPresented: $showingQueueSheet) {
            PodcastQueueAndHistoryView()
        }
        .tint(AppTheme.podcastPrimary)
    }

    #if os(iOS)
    @ViewBuilder
    private func downloadButton(for episode: Episode) -> some View {
        if let progress = downloads.progress[episode.audioURL] {
            CancelDownloadButton(progress: progress) {
                downloads.cancelDownload(of: episode)
            }
        } else if !downloads.isDownloaded(episode) {
            Button {
                downloads.download(
                    DownloadedEpisode(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode)
                )
            } label: {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(AppTheme.utilitySoftBackground))
                    .foregroundStyle(AppTheme.utilitySlate)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下载")
        } else {
            Button {
                downloadToDelete = episode
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(AppTheme.podcastIconTileActive))
                    .foregroundStyle(AppTheme.podcastPrimary)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("已下载，轻点删除")
        }
    }
    #endif

    private var episodeList: some View {
        List {
            #if os(iOS)
            // Every episode would show this same cover, so it shows once, here.
            HStack(spacing: 14) {
                CoverView(cover: Cover(name: subscription.name, imageURL: covers.url(for: subscription.id)))
                    .frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: subscription.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("共 \(episodes.count) 集")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
            #endif

            ForEach(episodes) { episode in
                let isCurrent = player.currentItem?.subscriptionID == subscription.id &&
                    player.currentItem?.episodeID == episode.id
                let queuePos = player.queuePosition(subscriptionID: subscription.id, episodeID: episode.id)

                HStack(alignment: .center, spacing: 12) {
                    Button {
                        #if os(iOS)
                        activeEpisodeNotes = EpisodeNotesPayload(episode: episode, podcastName: subscription.name)
                        #else
                        player.playEpisode(episode, from: subscription)
                        #endif
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: episode.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(isCurrent ? AppTheme.podcastPrimary : AppTheme.textPrimary)
                                .lineLimit(2)

                            HStack(spacing: 6) {
                                if !episode.metadataLine.isEmpty {
                                    Text(episode.metadataLine)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }

                                #if os(iOS)
                                if !isCurrent,
                                   let position = player.resumePosition(subscriptionID: subscription.id, episodeID: episode.id) {
                                    Text("听到 \(AudioPlayerManager.formatTime(position))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.podcastPrimary)
                                }
                                #endif

                                if let queuePos {
                                    Text(queuePos == 1 ? "下一集播放" : "队列 #\(queuePos)")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(AppTheme.podcastSoftBackground))
                                        .foregroundStyle(AppTheme.podcastPrimary)
                                }
                            }

                            if let summary = episode.summary, !summary.isEmpty {
                                let preview = summary
                                    .replacingOccurrences(of: "\n", with: " ")
                                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                                Text(verbatim: preview)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary.opacity(0.9))
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // 单行水平居中排列（从左到右：次要 → 主要）：[单集介绍（Mac）/ 下载（iPhone）] [添加到播放列表] [播放/暂停]
                    HStack(alignment: .center, spacing: 8) {
                        #if os(macOS)
                        Button {
                            activeEpisodeNotes = EpisodeNotesPayload(episode: episode, podcastName: subscription.name)
                        } label: {
                            Image(systemName: "doc.text")
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(AppTheme.utilitySoftBackground))
                                .foregroundStyle(AppTheme.utilitySlate)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("单集介绍")
                        .accessibilityLabel("单集介绍")
                        #else
                        downloadButton(for: episode)
                        #endif

                        if !isCurrent {
                            let isQueued = queuePos != nil
                            Button {
                                player.appendToQueue(episode: episode, from: subscription)
                            } label: {
                                Image(systemName: isQueued ? "checkmark" : "plus")
                                    .font(.system(size: isQueued ? 12 : 13, weight: isQueued ? .bold : .semibold))
                                    .frame(width: 28, height: 28)
                                    .background(
                                        Circle().fill(
                                            isQueued
                                                ? AppTheme.podcastIconTileActive
                                                : AppTheme.utilitySoftBackground
                                        )
                                    )
                                    .foregroundStyle(isQueued ? AppTheme.podcastPrimary : AppTheme.utilitySlate)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(isQueued ? "已在播放列表中" : "添加到播放列表")
                            .accessibilityLabel(isQueued ? "已在播放列表中" : "添加到播放列表")
                        }

                        Button {
                            player.playEpisode(episode, from: subscription)
                        } label: {
                            Image(systemName: isCurrent && player.isPlaying ? "pause.circle.fill" : playSymbol)
                                .font(.system(size: playSymbolSize, weight: .regular))
                                .frame(width: playSymbolSize + 4, height: playSymbolSize + 4)
                                .foregroundStyle(isCurrent ? AppTheme.podcastPrimary : AppTheme.utilitySlate)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isCurrent && player.isPlaying ? "暂停" : "播放")
                        .accessibilityLabel(isCurrent && player.isPlaying ? "暂停" : "播放")
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(isCurrent ? AppTheme.podcastRowHighlight : nil)
                .contextMenu {
                    if !isCurrent {
                        Button {
                            player.appendToQueue(episode: episode, from: subscription)
                        } label: {
                            Label("添加到播放列表", systemImage: "plus.circle")
                        }

                        Button {
                            player.playNext(episode: episode, from: subscription)
                        } label: {
                            Label("插队到下一集", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                    }

                    Button {
                        activeEpisodeNotes = EpisodeNotesPayload(episode: episode, podcastName: subscription.name)
                    } label: {
                        Label("查看单集介绍", systemImage: "doc.text")
                    }

                    #if os(iOS)
                    let isSaved = favorites.isFavorited(subscriptionID: subscription.id, episodeID: episode.id)
                    Button {
                        favorites.toggleFavorite(
                            subscriptionID: subscription.id,
                            podcastName: subscription.name,
                            episode: episode
                        )
                    } label: {
                        Label(isSaved ? "取消收藏" : "收藏单集", systemImage: isSaved ? "heart.slash" : "heart")
                    }
                    #endif
                }
            }

            #if os(iOS)
            if store.subscription(id: subscription.id) != nil {
                Section {
                    Button(role: .destructive) {
                        pendingDeletion = subscription
                    } label: {
                        HStack {
                            Spacer()
                            Label("删除订阅", systemImage: "trash")
                            Spacer()
                        }
                    }
                }
            }
            #endif
        }
        #if os(iOS)
        .showsDownloadErrors()
        .alert(
            "删除这一集的下载？",
            isPresented: Binding(
                get: { downloadToDelete != nil },
                set: { if !$0 { downloadToDelete = nil } }
            ),
            presenting: downloadToDelete
        ) { episode in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                downloads.delete(
                    DownloadedEpisode(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode)
                )
            }
        } message: { _ in
            Text("收藏和播放进度会保留。")
        }
        .confirmsDeletion(of: $pendingDeletion) { subscription in
            store.delete(subscription)
            dismiss()
        }
        .listStyle(.plain)
        #else
        .listStyle(.inset)
        #endif
    }

    private func loadEpisodes() async {
        isLoading = true
        errorMessage = nil
        do {
            let feed = try await RSSFeedService.shared.fetchFeed(from: subscription.urlString)
            episodes = feed.episodes
            feed.info.save(for: subscription.urlString)
            PodcastCoverStore.shared.set(feed.artworkURL, for: subscription.id)
            if let language = feed.language.flatMap(SpeechLanguage.init(languageTag:)) {
                store.setFeedLanguage(language, for: subscription.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - 独立的播客单集介绍数据与复用视图（与字幕状态/历史彻底隔离）

struct EpisodeNotesPayload: Identifiable, Equatable {
    let id: String
    let title: String
    let podcastName: String
    let metadataLine: String
    let notesText: String?

    init(episode: Episode, podcastName: String) {
        self.id = episode.id
        self.title = episode.title
        self.podcastName = podcastName
        self.metadataLine = episode.metadataLine
        let trimmed = episode.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notesText = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    static func from(playbackItem: PlaybackItem) -> EpisodeNotesPayload? {
        guard case .episode(_, let podcastName, let episode) = playbackItem else {
            return nil
        }
        return EpisodeNotesPayload(episode: episode, podcastName: podcastName)
    }

    var hasNotes: Bool {
        guard let notesText else { return false }
        return !notesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var extractedLinks: [URL] {
        guard let notesText, !notesText.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(notesText.startIndex..<notesText.endIndex, in: notesText)
        var seen = Set<String>()
        var result: [URL] = []
        for match in detector.matches(in: notesText, options: [], range: range) {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            if seen.insert(url.absoluteString).inserted {
                result.append(url)
            }
        }
        return result
    }

    var attributedNotes: AttributedString {
        guard let notesText else { return AttributedString("") }
        var attributed = AttributedString(notesText)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return attributed
        }
        let range = NSRange(notesText.startIndex..<notesText.endIndex, in: notesText)
        for match in detector.matches(in: notesText, options: [], range: range) {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let swiftRange = Range(match.range, in: notesText),
                  let attrRange = Range(swiftRange, in: attributed) else { continue }
            attributed[attrRange].link = url
            attributed[attrRange].underlineStyle = .single
        }
        return attributed
    }

    /// The notes as one paragraph. Blank lines would use up the few lines the player page shows.
    var previewText: String {
        (notesText ?? "")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    var copyableText: String {
        guard let notesText, !notesText.isEmpty else { return "" }
        var header = title
        if !metadataLine.isEmpty {
            header += "\n\(podcastName) · \(metadataLine)"
        } else if !podcastName.isEmpty {
            header += "\n\(podcastName)"
        }
        return "\(header)\n\n\(notesText)"
    }
}

/// 独立的单集介绍面板内容（支持复制、外链打开、一键关闭与独立空状态「暂无单集介绍」）
struct EpisodeNotesContentView: View {
    let payload: EpisodeNotesPayload?
    let showCloseButton: Bool
    let onClose: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var copiedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶部独立工具栏：复制介绍 + 一键关闭
            HStack(spacing: 8) {
                Label("单集介绍", systemImage: "doc.text")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if let payload, payload.hasNotes {
                    Button {
                        copyToClipboard(payload.copyableText)
                    } label: {
                        Label(
                            copiedFeedback ? "已复制" : "复制介绍",
                            systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(copiedFeedback ? AppTheme.statusPositiveSoftBackground : AppTheme.utilitySoftBackground)
                        )
                        .foregroundStyle(copiedFeedback ? AppTheme.statusPositive : AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                }

                if showCloseButton {
                    Button {
                        onClose()
                    } label: {
                        Label("关闭", systemImage: "xmark")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AppTheme.utilitySoftBackground))
                            .foregroundStyle(AppTheme.utilitySlate)
                    }
                    .buttonStyle(.plain)
                    .help("关闭单集介绍，返回实时字幕")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            Divider()

            if let payload, payload.hasNotes {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: payload.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)

                            let subtitleLine = payload.metadataLine.isEmpty
                                ? payload.podcastName
                                : "\(payload.podcastName) · \(payload.metadataLine)"
                            if !subtitleLine.isEmpty {
                                Text(verbatim: subtitleLine)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Text(payload.attributedNotes)
                            .font(.subheadline)
                            .foregroundStyle(.primary.opacity(0.92))
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)

                        let links = payload.extractedLinks
                        if !links.isEmpty {
                            Divider()
                                .padding(.top, 4)

                            VStack(alignment: .leading, spacing: 8) {
                                Text("相关外链（点击打开）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                ForEach(links, id: \.absoluteString) { link in
                                    Button {
                                        openURL(link)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "arrow.up.right.square")
                                                .font(.caption)
                                            Text(verbatim: link.host.map { "\($0)\(link.path == "/" ? "" : link.path)" } ?? link.absoluteString)
                                                .font(.caption)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Spacer(minLength: 4)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(AppTheme.utilitySoftBackground)
                                        )
                                        .foregroundStyle(AppTheme.utilitySlate)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.title2)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("暂无单集介绍")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("该播客单集的 RSS 源未提供文字简介，不影响实时字幕正常使用。")
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copyToClipboard(_ text: String) {
        guard !text.isEmpty else { return }
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            copiedFeedback = false
        }
    }
}

/// 分集列表页点开「介绍」时使用的独立 Sheet 弹窗
struct EpisodeNotesSheetView: View {
    let payload: EpisodeNotesPayload
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EpisodeNotesContentView(
                payload: payload,
                showCloseButton: false,
                onClose: { dismiss() }
            )
            .navigationTitle("单集介绍")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #else
            .frame(minWidth: 440, minHeight: 480)
            #endif
        }
        .tint(AppTheme.utilitySlate)
    }
}

// MARK: - 播客播放列表（Up Next 队列编辑）与播放历史弹窗

struct PodcastQueueToolbarButton: View {
    @EnvironmentObject private var player: AudioPlayerManager
    @State private var isHovering = false
    let action: () -> Void

    var body: some View {
        let hasItems = !player.podcastQueue.isEmpty
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "list.number")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(AppTheme.utilitySlate)
                Text(hasItems ? "播放列表 (\(player.podcastQueue.count))" : "播放列表")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.utilitySlate)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(
                    hasItems
                        ? AppTheme.utilityActiveBackground
                        : (isHovering ? AppTheme.utilitySoftBackground : Color.clear)
                )
            )
        }
        .buttonStyle(.plain)
        .tint(AppTheme.utilitySlate)
        .onHover { isHovering = $0 }
        .help("查看播客播放列表与播放历史")
        .accessibilityLabel("播放列表与历史")
    }
}

struct PodcastQueueAndHistoryView: View {
    private enum SectionTab: String, CaseIterable, Identifiable {
        case queue
        case history

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var selectedTab: SectionTab = .queue
    @State private var isHoveringClose = false

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            macHeader
            Divider()
            contentBody
        }
        .frame(minWidth: 480, minHeight: 580)
        #else
        NavigationStack {
            contentBody
                .navigationTitle("播放列表与历史")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        nativeCloseButton
                    }
                    if selectedTab == .queue && !player.podcastQueue.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            EditButton()
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        #endif
    }

    private var nativeCloseButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(isHoveringClose ? AppTheme.textPrimary : AppTheme.utilitySlate)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHoveringClose = $0 }
        #if os(macOS)
        .keyboardShortcut(.cancelAction)
        #endif
        .help("关闭")
        .accessibilityLabel("关闭")
    }

    #if os(macOS)
    private var macHeader: some View {
        HStack {
            nativeCloseButton
            Spacer()
            Text("播放列表与历史")
                .font(.headline)
                .lineLimit(1)
            Spacer()
            Color.clear
                .frame(width: 32, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
    #endif

    private var contentBody: some View {
        VStack(spacing: 0) {
            Picker("播客列表模式", selection: $selectedTab) {
                Text(player.podcastQueue.isEmpty ? "播放列表" : "播放列表 (\(player.podcastQueue.count))")
                    .tag(SectionTab.queue)
                Text(player.podcastPlayHistory.isEmpty ? "播放历史" : "播放历史 (\(player.podcastPlayHistory.count))")
                    .tag(SectionTab.history)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            Divider()

            if selectedTab == .queue {
                queueTabContent
            } else {
                historyTabContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(AppTheme.podcastPrimary)
    }

    private var queueTabContent: some View {
        VStack(spacing: 0) {
            if let current = player.currentItem, !current.isLive {
                HStack(spacing: 10) {
                    Image(systemName: player.isPlaying ? "waveform" : "pause.circle")
                        .foregroundStyle(AppTheme.podcastPrimary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("正在播放")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.podcastPrimary)
                        Text(verbatim: current.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Text(verbatim: current.subtitle)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(AppTheme.podcastCardSoftTint)

                Divider()
            }

            HStack {
                Text(player.podcastQueue.isEmpty ? "接下来播放" : "接下来播放 · 共 \(player.podcastQueue.count) 集（支持拖拽或按钮调序）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                if !player.podcastQueue.isEmpty {
                    Button("清空") {
                        player.clearPodcastQueue()
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.destructive)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 9)

            if player.podcastQueue.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "list.number")
                        .font(.title2)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("播放列表为空")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("在播客单集列表点击「添加到播放列表」图标即可按添加顺序加入待播队列，播完当前单集或点「播放下一集」会自动按顺序衔接播放。")
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                Spacer()
            } else {
                List {
                    ForEach(player.podcastQueue) { entry in
                        let index = player.podcastQueue.firstIndex(where: { $0.id == entry.id }) ?? 0
                        queueRow(entry, at: index)
                    }
                    .onMove { source, destination in
                        player.moveQueueItems(from: source, to: destination)
                    }
                    .onDelete { offsets in
                        player.removeFromQueue(at: offsets)
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func queueRow(_ entry: QueuedPodcastEpisode, at index: Int) -> some View {
        HStack(spacing: 10) {
            Text(index == 0 ? "下一集" : "#\(index + 1)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(index == 0 ? AppTheme.podcastIconTileActive : AppTheme.neutralChipBackground)
                )
                .foregroundStyle(index == 0 ? AppTheme.podcastPrimary : AppTheme.textSecondary)

            Button {
                player.playQueuedEpisode(entry)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: entry.episode.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    let meta = [entry.podcastName, entry.episode.durationText]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                    Text(verbatim: meta)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("立即播放该单集")

            HStack(spacing: 4) {
                Button {
                    player.moveQueueItemUp(entry)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(AppTheme.utilitySoftBackground))
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .opacity(index == 0 ? 0.35 : 1)
                .help("上移一位")
                .accessibilityLabel("上移")

                Button {
                    player.moveQueueItemDown(entry)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.utilitySlate)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(AppTheme.utilitySoftBackground))
                }
                .buttonStyle(.plain)
                .disabled(index >= player.podcastQueue.count - 1)
                .opacity(index >= player.podcastQueue.count - 1 ? 0.35 : 1)
                .help("下移一位")
                .accessibilityLabel("下移")

                Button {
                    player.removeFromQueue(entry)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(AppTheme.destructive)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(AppTheme.destructiveSoftBackground))
                }
                .buttonStyle(.plain)
                .help("从播放列表移除")
                .accessibilityLabel("删除")
            }
        }
        .padding(.vertical, 4)
    }

    private var historyTabContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text(player.podcastPlayHistory.isEmpty ? "最近收听的播客单集" : "最近收听 · 共 \(player.podcastPlayHistory.count) 集")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !player.podcastPlayHistory.isEmpty {
                    Button("清空历史") {
                        player.clearPodcastHistory()
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.destructive)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 9)

            if player.podcastPlayHistory.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title2)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("暂无播放历史")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("收听过的播客单集会自动保存在这里，支持随时回听或加入下一集播放。")
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 28)
                Spacer()
            } else {
                List {
                    ForEach(player.podcastPlayHistory) { entry in
                        historyRow(entry)
                    }
                    .onDelete { offsets in
                        player.removeFromHistory(at: offsets)
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func historyRow(_ entry: PodcastPlayHistoryEntry) -> some View {
        let isQueued = player.queuePosition(subscriptionID: entry.subscriptionID, episodeID: entry.episode.id) != nil

        return HStack(spacing: 10) {
            Button {
                player.playFromHistory(entry)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: entry.episode.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        Text(verbatim: "\(entry.podcastName) · \(entry.formattedPlayedDate)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if entry.completed {
                            Text("已播完")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(AppTheme.statusPositiveSoftBackground))
                                .foregroundStyle(AppTheme.statusPositive)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("重新播放该单集")

            HStack(spacing: 6) {
                Button {
                    player.appendToQueue(
                        subscriptionID: entry.subscriptionID,
                        podcastName: entry.podcastName,
                        episode: entry.episode
                    )
                } label: {
                    Image(systemName: isQueued ? "checkmark" : "plus")
                        .font(.system(size: isQueued ? 12 : 13, weight: isQueued ? .bold : .semibold))
                        .foregroundStyle(isQueued ? AppTheme.podcastPrimary : AppTheme.utilitySlate)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(
                                isQueued
                                    ? AppTheme.podcastIconTileActive
                                    : AppTheme.utilitySoftBackground
                            )
                        )
                }
                .buttonStyle(.plain)
                .help(isQueued ? "已在播放列表中" : "添加到播放列表")
                .accessibilityLabel(isQueued ? "已在播放列表中" : "添加到播放列表")

                Button {
                    player.removeFromHistory(entry)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(AppTheme.destructive)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(AppTheme.destructiveSoftBackground))
                }
                .buttonStyle(.plain)
                .help("删除该条历史记录")
                .accessibilityLabel("删除历史")
            }
        }
        .padding(.vertical, 4)
    }
}
