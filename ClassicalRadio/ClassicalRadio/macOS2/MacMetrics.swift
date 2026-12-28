#if os(macOS)
import SwiftUI

/// How large the things a pointer clicks are. One place, so the bar and the rows stay in step.
enum MacMetrics {
    static let barHeight: CGFloat = 80
    static let playButton: CGFloat = 42
    static let playSymbol: CGFloat = 17
    /// 15 seconds back and ahead, and the next episode.
    static let skipSymbol: CGFloat = 22

    /// The square an icon button of the bar is hit in, and the symbol in it.
    static let toolButton: CGFloat = 32
    static let toolSymbol: CGFloat = 16
    static let toolFont = Font.system(size: toolSymbol, weight: .medium)

    /// The symbols of the buttons that show in a row under the pointer.
    static let rowSymbolScale = Image.Scale.large

    /// The window narrows in steps and hides nothing: the bar drops its words,
    /// then the sidebar keeps only its icons, then the podcasts only their covers.
    static let roomyBarMinWindowWidth: CGFloat = 960
    static let sidebarNamesMinWindowWidth: CGFloat = 1000
    static let podcastNamesMinWindowWidth: CGFloat = 820
    /// Not narrower than the three buttons of the window above it.
    static let sidebarIconsWidth: CGFloat = 84
    static let podcastNamesWidth: CGFloat = 200
    /// The 40 of a cover and the margins the list keeps on both sides of a row.
    static let podcastCoversWidth: CGFloat = 80

    /// The panel on the right takes its share of the window, between what it needs and what reads well.
    static func panelWidth(windowWidth: CGFloat) -> CGFloat {
        min(max(windowWidth * 0.3, 250), 330)
    }

    /// The lists of tracks and episodes: the cover of a row, and the room at its end for two buttons.
    static let rowCover: CGFloat = 36
    static let rowActions: CGFloat = 56
}
#endif
