import SwiftUI

/// The square cover of a station, podcast, episode or track. It takes the size it is given.
struct CoverView: View {
    /// The side in lists, the mini bar and the captions page.
    static let smallSide: CGFloat = 42

    let cover: Cover

    @State private var loaded: (url: URL, image: CGImage)?

    /// A picture in memory shows at once. One loaded for another address is never shown.
    private var image: CGImage? {
        guard let url = cover.imageURL else { return nil }
        return loaded?.url == url ? loaded?.image : CoverImageLoader.shared.cached(url)
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                CoverTileView(tile: cover.tile)
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: side, height: side)
                        .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: side * 0.16, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(.easeInOut(duration: 0.35), value: image)
        .task(id: cover.imageURL) {
            guard let url = cover.imageURL, let image = await CoverImageLoader.shared.image(for: url) else { return }
            loaded = (url, image)
        }
        .accessibilityHidden(true)
    }
}
