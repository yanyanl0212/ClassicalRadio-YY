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
    var titleLines = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .fontWeight(.medium)
                .foregroundStyle(tint ?? AppTheme.textPrimary)
                .lineLimit(titleLines)
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

/// What is left of the gray line of a row too narrow for all of it.
enum MacRowNarrowing {
    /// The details go one by one from the end, then the status: a track keeps its performer.
    case keepsFirstDetail
    /// The details go one by one from the start: an episode keeps how far it was heard.
    case keepsStatus
}

/// The row every list of tracks and episodes shares: cover, the title over one gray line, and at its end
/// the buttons that wait for the pointer. Their room is always kept, so nothing moves when they show.
struct MacListRow<Actions: View>: View {
    var cover: Cover?
    let title: String
    var tint: Color?
    /// In a fixed order: what is about the item itself, where it comes from, when.
    var details: [Text] = []
    /// The end of the gray line. It is left out before it is cut short.
    var status: Text?
    /// A narrow row leaves parts out whole instead of cutting each of them short.
    var narrowing = MacRowNarrowing.keepsFirstDetail
    /// The colour of the row of what is playing.
    var highlight: Color?
    var action: (() -> Void)?
    @ViewBuilder let actions: (_ isHovered: Bool) -> Actions

    var body: some View {
        MacRow(highlight: highlight, action: action) { _ in
            HStack(spacing: 12) {
                if let cover {
                    CoverView(cover: cover)
                        .frame(width: MacMetrics.rowCover, height: MacMetrics.rowCover)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .fontWeight(.medium)
                        .foregroundStyle(tint ?? AppTheme.textPrimary)
                    ViewThatFits(in: .horizontal) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            HStack(spacing: 0) {
                                if let details = Self.joined(line.details) {
                                    details
                                    if line.status != nil {
                                        Text(verbatim: " · ")
                                    }
                                }
                                line.status?
                                    .fixedSize()
                            }
                        }
                    }
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        } actions: { isHovered in
            HStack(spacing: 8) {
                actions(isHovered)
            }
            .frame(width: MacMetrics.rowActions, alignment: .trailing)
        }
    }

    /// The gray line at each width, the fullest first. Only the last one can be cut short.
    private var lines: [(details: [Text], status: Text?)] {
        var lines = stride(from: details.count, to: 0, by: -1).map { count in
            (details: Array(narrowing == .keepsStatus ? details.suffix(count) : details.prefix(count)), status: status)
        }
        if status != nil {
            if narrowing == .keepsStatus || details.isEmpty {
                lines.append((details: [], status: status))
            } else {
                lines.append((details: Array(details.prefix(1)), status: nil))
            }
        }
        return lines
    }

    private static func joined(_ texts: [Text]) -> Text? {
        guard var line = texts.first else { return nil }
        for text in texts.dropFirst() {
            line = Text("\(line) · \(text)")
        }
        return line
    }
}

extension Text {
    /// A part of the gray line of a row. Nil when there is nothing to say.
    static func detail(_ string: String?, tint: Color? = nil) -> Text? {
        guard let string, !string.isEmpty else { return nil }
        let text = Text(verbatim: string)
        return tint.map { text.foregroundStyle($0).fontWeight(.semibold) } ?? text
    }
}

enum MacPasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
#endif
