import SwiftUI
import UIKit

/// 电台介绍窗口
struct StationInfoView: View {
    let station: Subscription

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SubscriptionStore
    @State private var isAddressCopied = false
    @State private var pendingDeletion: Subscription?

    var body: some View {
        let info = StationCatalog.info(for: station.urlString)

        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: station.name)
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(info?.summary ?? "这是你自己添加的电台，暂时没有介绍。")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    LabeledContent("字幕语言", value: store.speechLanguage(for: station.id).label)
                    if let sendsTrackTitles = info?.sendsTrackTitles {
                        LabeledContent("曲目信息", value: sendsTrackTitles ? "有" : "没有")
                    }
                    LabeledContent("来源", value: station.hostDisplay)
                    Button(isAddressCopied ? "已复制" : "复制电台地址") {
                        UIPasteboard.general.string = station.urlString
                        isAddressCopied = true
                    }
                }

                // Test stations are not in the list, so they cannot be deleted.
                if store.subscriptions.contains(where: { $0.id == station.id }) {
                    Section {
                        Button(role: .destructive) {
                            pendingDeletion = station
                        } label: {
                            HStack {
                                Spacer()
                                Label("删除电台", systemImage: "trash")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle("电台介绍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .confirmsDeletion(of: $pendingDeletion) { station in
                store.delete(station)
                dismiss()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
    }
}
