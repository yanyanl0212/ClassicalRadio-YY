import Foundation

/// The square picture of something that can be played. The tile is always there,
/// and shows until the image has loaded or when there is none.
struct Cover: Equatable {
    let imageURL: URL?
    let tile: CoverTile

    init(name: String, imageURL: URL? = nil) {
        self.imageURL = imageURL
        tile = CoverTile(name: name)
    }

    /// A station shows the album of the track it plays, or its own tile.
    static func radio(stationName: String, track: AppleMusicLookup?) -> Cover {
        Cover(name: stationName, imageURL: track?.coverURL)
    }

    /// An episode shows its own image, or else the one of its podcast.
    static func podcast(name: String, episodeImage: URL?, podcastImage: URL?) -> Cover {
        Cover(name: name, imageURL: episodeImage ?? podcastImage)
    }

    static func playing(_ item: PlaybackItem, track: AppleMusicLookup?, podcastImage: URL?) -> Cover {
        switch item {
        case .live(_, let name, _):
            return radio(stationName: name, track: track)
        case .episode(_, let podcastName, let episode):
            return podcast(name: podcastName, episodeImage: episode.artworkURL, podcastImage: podcastImage)
        case .recording(let recording, _):
            return Cover(name: recording.stationName)
        }
    }
}
