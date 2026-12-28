import Foundation

/// What the track card says about Apple Music, in one place for the phone and the Mac.
extension AppleMusicMatchLevel {
    var statusText: String {
        switch self {
        case .exactTrack: return "Apple Music 里找到了"
        case .approximateVersion: return "找到的版本可能不同"
        case .searchFallback: return "Apple Music 里没找到"
        }
    }

    /// Where the button leads: the track, or a search page when nothing matched.
    var openActionTitle: String {
        self == .searchFallback ? "去 Apple Music 搜" : "去 Apple Music 看"
    }
}

extension AppleMusicLookup {
    static let matchNoteTitle = "关于封面与链接"
    static let matchNote = "封面与链接取自 Apple Music 中的同名曲目，可能与电台播放的版本不同。"

    /// The cover on the page is the one of this match, so the same doubt applies to it.
    /// An approximate match already says so in its status.
    var needsMatchNote: Bool {
        level == .exactTrack && coverURL != nil
    }
}
