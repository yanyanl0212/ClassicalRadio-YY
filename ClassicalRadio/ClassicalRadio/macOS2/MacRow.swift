#if os(macOS)
import SwiftUI

/// A list row for a pointer. It lights up under the pointer, one click anywhere on it acts,
/// and the buttons at its end may wait for the pointer before they show.
struct MacRow<Content: View, Actions: View>: View {
    /// The colour of the row of what is playing.
    var highlight: Color?
    /// Nil for a row that only acts through its buttons.
    var action: (() -> Void)?
    @ViewBuilder let content: (_ isHovered: Bool) -> Content
    @ViewBuilder let actions: (_ isHovered: Bool) -> Actions

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            if let action {
                Button(action: action) {
                    label
                }
                .buttonStyle(.plain)
            } else {
                label
            }

            actions(isHovered)
                .buttonStyle(.borderless)
                .imageScale(MacMetrics.rowSymbolScale)
        }
        .frame(minHeight: 44)
        .onHover { isHovered = $0 }
        .listRowBackground(highlight ?? (isHovered ? Color.primary.opacity(0.05) : Color.clear))
    }

    private var label: some View {
        content(isHovered)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// Title over a gray line, as most rows have.
struct MacRowText: View {
    let title: String
    let detail: String
    var tint: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .fontWeight(.medium)
                .foregroundStyle(tint ?? AppTheme.textPrimary)
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

enum MacPasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
#endif
