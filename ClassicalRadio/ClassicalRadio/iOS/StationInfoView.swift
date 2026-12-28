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
        // Test stations are not in the list, so they cannot be changed or deleted.
        let isInList = store.subscriptions.contains { $0.id == station.id }

        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: station.name)
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)
                        SubscriptionSummaryField(subscription: store.subscription(id: station.id) ?? station, isEditable: isInList)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    SubscriptionCaptionLanguagePicker(subscription: station)
                        .disabled(!isInList)
                    if let sendsTrackTitles = info?.sendsTrackTitles {
                        LabeledContent("曲目信息", value: sendsTrackTitles ? "有" : "没有")
                    }
                    LabeledContent("来源", value: station.hostDisplay)
                    Button(isAddressCopied ? "已复制" : "复制电台地址") {
                        UIPasteboard.general.string = station.urlString
                        isAddressCopied = true
                    }
                }

                if isInList {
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
