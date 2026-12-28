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
    var detailTint: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .fontWeight(.medium)
                .foregroundStyle(tint ?? AppTheme.textPrimary)
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.callout)
                    .foregroundStyle(detailTint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            }
        }
        .lineLimit(1)
    }
}

/// The columns the lists of saved and heard things share: cover, name, where it comes from, and when.
/// The name gives way first when the window narrows.
private struct MacMineColumns<Leading: View, Name: View>: View {
    let leading: Leading
    let name: Name
    /// Nil where there is no room for the column, as in the panel.
    let source: Text?
    let time: Text

    var body: some View {
        HStack(spacing: 12) {
            leading
                .frame(width: MacMetrics.mineCover)
            name
                .frame(minWidth: 40, maxWidth: .infinity, alignment: .leading)
            if let source {
                source
                    .frame(minWidth: 60, maxWidth: 150, alignment: .leading)
            }
            // Wide enough for "00:00" and for a date, whatever the digits.
            time
                .monospacedDigit()
                .fixedSize()
                .frame(width: 64, alignment: .leading)
        }
        .lineLimit(1)
    }
}

/// The names of the columns, as the first row of a list of `MacMineRow`.
struct MacMineHeader: View {
    var actionsWidth = MacMetrics.mineActions

    var body: some View {
        MacMineColumns(leading: Color.clear.frame(height: 1), name: Text("名字"), source: Text("来源"), time: Text("时间"))
            .padding(.trailing, actionsWidth + 8)
            .font(.caption)
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }
}

/// A row of saved tracks, saved episodes, heard tracks or heard episodes. The room for the buttons at its end is always kept,
/// so nothing moves when the pointer brings them out.
struct MacMineRow<Actions: View>: View {
    let cover: Cover
    let title: String
    /// Only what is about the item itself: the performer, or how far the listener got.
    let detail: String
    var tint: Color?
    var detailTint: Color?
    let source: String?
    let time: String
    var actionsWidth = MacMetrics.mineActions
    var action: (() -> Void)?
    @ViewBuilder let actions: (_ isHovered: Bool) -> Actions

    var body: some View {
        MacRow(action: action) { _ in
            MacMineColumns(
                leading: CoverView(cover: cover).frame(height: MacMetrics.mineCover),
                name: MacRowText(title: title, detail: detail, tint: tint, detailTint: detailTint),
                source: source.map { Text(verbatim: $0).foregroundStyle(.secondary) },
                time: Text(verbatim: time).font(.callout).foregroundStyle(.secondary)
            )
        } actions: { isHovered in
            HStack(spacing: 8) {
                actions(isHovered)
            }
            .frame(width: actionsWidth, alignment: .trailing)
        }
    }
}

enum MacPasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
#endif
