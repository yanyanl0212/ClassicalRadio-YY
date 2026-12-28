#if os(macOS)
import SwiftUI

/// The episodes of one podcast: its cover and name, then a row for each episode with date, length and progress.
struct MacEpisodeList: View {
    let podcast: Subscription

    @EnvironmentObject private var store: SubscriptionStore
    @ObservedObject private var covers = PodcastCoverStore.shared

    @State private var episodes: [Episode] = []
    @State private var author: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var shownNotes: EpisodeNotesPayload?
    @State private var isShowingInfo = false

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
                        Task { await load() }
                    }
                }
            } else if episodes.isEmpty {
                ContentUnavailableView {
                    Label("暂无单集", systemImage: "tray")
                } description: {
                    Text("点右上角的刷新，重新获取这个播客的单集。")
                }
            } else {
                List {
                    header
                        .listRowSeparator(.hidden)
                    Section {
                        ForEach(episodes) { episode in
                            MacEpisodeRow(episode: episode, podcast: podcast) {
                                shownNotes = EpisodeNotesPayload(episode: episode, podcastName: podcast.name)
                            }
                        }
                    } header: {
                        MacEpisodeColumns(
                            title: Text("标题"), date: Text("日期"), length: Text("时长"), progress: Text("进度")
                        )
                        .padding(.trailing, MacEpisodeColumns<Text>.actionsWidth + 8)
                    }
                }
            }
        }
        .navigationTitle(podcast.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await load() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(isLoading)
                .help("刷新单集列表")
            }
        }
        .focusedSceneValue(\.macRefresh, isLoading ? nil : { Task { await load() } })
        .task {
            if episodes.isEmpty {
                await load()
            }
        }
        .sheet(item: $shownNotes) { notes in
            EpisodeNotesSheetView(payload: notes)
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            CoverView(cover: Cover(name: podcast.name, imageURL: covers.url(for: podcast.id)))
                .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: podcast.name)
                    .font(.title2.weight(.bold))
                Text(verbatim: [author, "共 \(episodes.count) 集"].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)

                HStack {
                    // A test podcast is not in the user's list, so it cannot be pinned.
                    if let saved = store.subscriptions.first(where: { $0.id == podcast.id }) {
                        Button {
                            store.toggleStar(saved)
                        } label: {
                            Label(
                                saved.starredAt == nil ? "置顶" : "取消置顶",
                                systemImage: saved.starredAt == nil ? "pin" : "pin.fill"
                            )
                        }
                    }
                    Button {
                        isShowingInfo = true
                    } label: {
                        Label("节目介绍", systemImage: "info.circle")
                    }
                    .popover(isPresented: $isShowingInfo, arrowEdge: .bottom) {
                        MacSubscriptionInfo(subscription: podcast)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 8)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let feed = try await RSSFeedService.shared.fetchFeed(from: podcast.urlString)
            episodes = feed.episodes
            author = feed.author
            feed.info.save(for: podcast.urlString)
            PodcastCoverStore.shared.set(feed.artworkURL, for: podcast.id)
            if let language = feed.language.flatMap(SpeechLanguage.init(languageTag:)) {
                store.setFeedLanguage(language, for: podcast.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

/// The columns of the episode list, so the header and every row line up.
struct MacEpisodeColumns<Title: View>: View {
    /// The room each row keeps at its end for the buttons under the pointer.
    static var actionsWidth: CGFloat { 56 }

    let title: Title
    let date: Text
    let length: Text
    let progress: Text

    var body: some View {
        HStack(spacing: 12) {
            title
                .frame(maxWidth: .infinity, alignment: .leading)
            date
                .frame(width: 116, alignment: .leading)
            length
                .frame(width: 64, alignment: .leading)
            progress
                .frame(width: 78, alignment: .leading)
        }
        .lineLimit(1)
    }
}
#endif
