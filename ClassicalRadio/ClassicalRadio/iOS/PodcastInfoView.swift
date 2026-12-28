import SwiftUI
import UIKit

/// 节目介绍窗口：播客自己写的简介，读自它的订阅地址
struct PodcastInfoView: View {
    let podcast: Subscription

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SubscriptionStore
    @State private var info: PodcastInfo?
    @State private var didFail = false
    @State private var isAddressCopied = false
    @State private var pendingDeletion: Subscription?

    var body: some View {
        // Test podcasts are not in the list, so they cannot be changed or deleted.
        let isInList = store.subscriptions.contains { $0.id == podcast.id }

        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: podcast.name)
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)
                        Group {
                            SubscriptionSummaryField(
                                subscription: store.subscription(id: podcast.id) ?? podcast,
                                isEditable: isInList
                            )
                            feedNotes
                        }
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    SubscriptionCaptionLanguagePicker(subscription: podcast)
                        .disabled(!isInList)
                    if let info {
                        if let author = info.author {
                            LabeledContent("作者", value: author)
                        }
                        // A language captions support shows in the row above.
                        if let language = info.language, SpeechLanguage(languageTag: language) == nil {
                            LabeledContent("语言", value: language)
                        }
                        LabeledContent("单集", value: "共 \(info.episodeCount) 集")
                        if let latest = info.latestEpisodeDate {
                            LabeledContent("最近更新", value: latest.formatted(.dateTime.year().month().day()))
                        }
                    }
                    LabeledContent("来源", value: podcast.hostDisplay)
                    Button(isAddressCopied ? "已复制" : "复制订阅地址") {
                        UIPasteboard.general.string = podcast.urlString
                        isAddressCopied = true
                    }
                }

                if isInList {
                    Section {
                        Button(role: .destructive) {
                            pendingDeletion = podcast
                        } label: {
                            HStack {
                                Spacer()
                                Label("删除播客", systemImage: "trash")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle("节目介绍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .confirmsDeletion(of: $pendingDeletion) { podcast in
                store.delete(podcast)
                dismiss()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
        .task {
            await load()
        }
    }

    @ViewBuilder
    /// What the podcast says about itself in its feed.
    private var feedNotes: some View {
        if let text = info?.summary {
            Text(verbatim: text)
        } else if info != nil {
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

    /// Shows what was read before at once, then reads again for new episodes.
    private func load() async {
        info = PodcastInfo.saved(for: podcast.urlString)
        do {
            let fresh = try await RSSFeedService.shared.fetchFeed(from: podcast.urlString).info
            fresh.save(for: podcast.urlString)
            info = fresh
        } catch {
            didFail = info == nil
        }
    }
}
