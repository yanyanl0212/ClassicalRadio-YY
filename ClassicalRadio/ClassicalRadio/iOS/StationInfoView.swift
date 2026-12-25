import SwiftUI
import UIKit

/// 电台介绍窗口
struct StationInfoView: View {
    let station: Subscription

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SubscriptionStore
    @State private var isAddressCopied = false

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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .tint(AppTheme.utilitySlate)
    }
}
