import SwiftUI

/// Draws a cover tile: the colour, and the name in white on at most three lines.
struct CoverTileView: View {
    let tile: CoverTile

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            Color(
                red: Double((tile.color >> 16) & 0xFF) / 255,
                green: Double((tile.color >> 8) & 0xFF) / 255,
                blue: Double(tile.color & 0xFF) / 255
            )
            .overlay {
                Text(verbatim: tile.label)
                    .font(.system(size: side * 0.19, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    // A long name gets smaller before it is cut.
                    .minimumScaleFactor(0.5)
                    .padding(side * 0.07)
            }
        }
    }

    /// The tile as a picture, for the lock screen.
    @MainActor
    static func image(of tile: CoverTile) -> CGImage? {
        ImageRenderer(content: CoverTileView(tile: tile).frame(width: 600, height: 600)).cgImage
    }
}
