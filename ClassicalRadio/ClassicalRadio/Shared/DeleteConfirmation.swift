import SwiftUI

extension View {
    /// Asks before it deletes a station or podcast. Deleting cannot be undone.
    func confirmsDeletion(of pending: Binding<Subscription?>, onDelete: @escaping (Subscription) -> Void) -> some View {
        alert(
            "删除「\(pending.wrappedValue?.name ?? "")」？",
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { if !$0 { pending.wrappedValue = nil } }
            ),
            presenting: pending.wrappedValue
        ) { subscription in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                onDelete(subscription)
            }
        } message: { subscription in
            Text(subscription.type == .radio ? "删除后要重新添加地址才能找回。" : "收藏的单集和播放历史会保留。")
        }
    }
}
