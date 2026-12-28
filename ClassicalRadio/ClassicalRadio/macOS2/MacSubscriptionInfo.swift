#if os(macOS)
import SwiftUI

/// What the app knows about a station or podcast, shown in a popover beside its ⓘ.
struct MacSubscriptionInfo: View {
    let subscription: Subscription

    @Environment(\.dismiss) private var dismiss
    @Environment(\.macAskToDelete) private var askToDelete
    @EnvironmentObject private var store: SubscriptionStore

    @State private var podcastInfo: PodcastInfo?
    @State private var didFail = false
    @State private var isAddressCopied = false

    private var isRadio: Bool { subscription.type == .radio }
    /// Test stations are not in the list, so they cannot be changed or deleted.
    private var isInList: Bool { store.subscriptions.contains { $0.id == subscription.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: subscription.name)
                    .font(.headline)
                Group {
                    SubscriptionSummaryField(
                        subscription: store.subscription(id: subscription.id) ?? subscription,
                        isEditable: isInList
                    )
                    if !isRadio {
                        feedNotes
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("字幕语言")
                        .foregroundStyle(.secondary)
                    SubscriptionCaptionLanguagePicker(subscription: subscription)
                        .labelsHidden()
                        .fixedSize()
                        .disabled(!isInList)
                }
                if isRadio {
                    stationFacts
                } else {
                    podcastFacts
                }
                fact("来源", subscription.hostDisplay)
            }
            .font(.callout)

            HStack {
                Button(isAddressCopied ? "已复制" : (isRadio ? "复制电台地址" : "复制订阅地址")) {
                    MacPasteboard.copy(subscription.urlString)
                    isAddressCopied = true
                }
                Spacer()
                if isInList {
                    Button(isRadio ? "删除电台…" : "删除播客…", role: .destructive) {
                        dismiss()
                        askToDelete(subscription)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .task {
            if !isRadio {
                await loadPodcastInfo()
            }
        }
    }

    @ViewBuilder
    /// What the podcast says about itself in its feed.
    private var feedNotes: some View {
        if let text = podcastInfo?.summary {
            ScrollView {
                Text(verbatim: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180)
        } else if podcastInfo != nil {
            EmptyView()
        } else if didFail {
            Text("没能读到介绍，请检查网络后再试。")
        } else {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("正在读取介绍…")
            }
        }
    }

    @ViewBuilder
    private var stationFacts: some View {
        if let sendsTrackTitles = StationCatalog.info(for: subscription.urlString)?.sendsTrackTitles {
            fact("曲目信息", sendsTrackTitles ? "有" : "没有")
        }
    }

    @ViewBuilder
    private var podcastFacts: some View {
        if let podcastInfo {
            if let author = podcastInfo.author {
                fact("作者", author)
            }
            // A language captions support shows in the row above.
            if let language = podcastInfo.language, SpeechLanguage(languageTag: language) == nil {
                fact("语言", language)
            }
            fact("单集", "共 \(podcastInfo.episodeCount) 集")
            if let latest = podcastInfo.latestEpisodeDate {
                fact("最近更新", latest.formatted(.dateTime.year().month().day()))
            }
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .lineLimit(1)
                .textSelection(.enabled)
        }
    }

    /// Shows what was read before at once, then reads again for new episodes.
    private func loadPodcastInfo() async {
        podcastInfo = PodcastInfo.saved(for: subscription.urlString)
        do {
            let fresh = try await RSSFeedService.shared.fetchFeed(from: subscription.urlString).info
            fresh.save(for: subscription.urlString)
            podcastInfo = fresh
        } catch {
            didFail = podcastInfo == nil
        }
    }
}
#endif
