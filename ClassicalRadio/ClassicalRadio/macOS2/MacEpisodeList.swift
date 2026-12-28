#if os(macOS)
import SwiftUI

/// What the feeds of the podcasts held when they were read last. It lasts as long as the window,
/// so a podcast gone back to shows its episodes at once.
@MainActor
final class MacLoadedFeeds {
    struct Feed {
        let episodes: [Episode]
        let author: String?
    }

    var feeds: [UUID: Feed] = [:]
}

/// The episodes of one podcast: its cover and name over a row for each episode.
struct MacEpisodeList: View {
    let podcast: Subscription
    let loaded: MacLoadedFeeds

    @EnvironmentObject private var store: SubscriptionStore
    @ObservedObject private var covers = PodcastCoverStore.shared

    @State private var episodes: [Episode]
    @State private var author: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var shownNotes: EpisodeNotesPayload?
    @State private var isShowingInfo = false

    init(podcast: Subscription, loaded: MacLoadedFeeds) {
        self.podcast = podcast
        self.loaded = loaded
        let feed = loaded.feeds[podcast.id]
        _episodes = State(initialValue: feed?.episodes ?? [])
        _author = State(initialValue: feed?.author)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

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
                        Task { await load() }
                    }
                }
            } else if episodes.isEmpty {
                ContentUnavailableView {
                    Label("暂无单集", systemImage: "tray")
                } actions: {
                    Button("刷新") {
                        Task { await load() }
                    }
                }
            } else {
                List(episodes) { episode in
                    MacEpisodeRow(episode: episode, podcast: podcast) {
                        shownNotes = EpisodeNotesPayload(episode: episode, podcastName: podcast.name)
                    }
                }
            }
        }
        .focusedSceneValue(\.macRefresh, isLoading ? nil : { Task { await load() } })
        // Episodes shown from the last time are brought up to date without a word about it.
        .task {
            await load(quietly: !episodes.isEmpty)
        }
        .sheet(item: $shownNotes) { notes in
            EpisodeNotesSheetView(payload: notes)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            CoverView(cover: Cover(name: podcast.name, imageURL: covers.url(for: podcast.id)))
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: podcast.name)
                    .font(.headline)
                // The author gives way to the count.
                HStack(spacing: 0) {
                    Text(verbatim: author ?? "")
                    Text(verbatim: episodes.isEmpty ? "" : [
                        author == nil ? nil : "",
                        "共 \(episodes.count) 集",
                        isLoading ? "正在刷新…" : nil,
                    ]
                        .compactMap { $0 }
                        .joined(separator: " · "))
                        .fixedSize()
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            // A test podcast is not in the user's list, so it cannot be pinned.
            if let saved = store.subscriptions.first(where: { $0.id == podcast.id }) {
                Button {
                    store.toggleStar(saved)
                } label: {
                    Image(systemName: saved.starredAt == nil ? "pin" : "pin.fill")
                }
                .help(saved.starredAt == nil ? "置顶" : "取消置顶")
                .accessibilityLabel(saved.starredAt == nil ? "置顶" : "取消置顶")
            }
            Button {
                isShowingInfo = true
            } label: {
                Image(systemName: "info.circle")
            }
            .help("节目介绍")
            .accessibilityLabel("节目介绍")
            .popover(isPresented: $isShowingInfo, arrowEdge: .bottom) {
                MacSubscriptionInfo(subscription: podcast)
            }
        }
        .buttonStyle(.borderless)
        .imageScale(MacMetrics.rowSymbolScale)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func load(quietly: Bool = false) async {
        if !quietly {
            isLoading = true
            errorMessage = nil
        }
        defer {
            if !quietly {
                isLoading = false
            }
        }
        do {
            let feed = try await RSSFeedService.shared.fetchFeed(from: podcast.urlString)
            episodes = feed.episodes
            author = feed.author
            loaded.feeds[podcast.id] = .init(episodes: feed.episodes, author: feed.author)
            feed.info.save(for: podcast.urlString)
            PodcastCoverStore.shared.set(feed.artworkURL, for: podcast.id)
            if let language = feed.language.flatMap(SpeechLanguage.init(languageTag:)) {
                store.setFeedLanguage(language, for: podcast.id)
            }
        } catch {
            print("[ClassicalRadio][Feed] \(error)")
            if !quietly {
                errorMessage = "没能取到单集，检查一下网络再试"
            }
        }
    }
}
#endif
