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

    /// The lists of saved and heard things: the cover of a row, and the room at its end for two buttons.
    static let mineCover: CGFloat = 36
    static let mineActions: CGFloat = 56
}
#endif
