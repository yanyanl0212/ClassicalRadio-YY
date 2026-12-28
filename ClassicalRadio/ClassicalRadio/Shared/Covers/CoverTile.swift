import Foundation

/// The square drawn when there is no picture: one colour, with the name of the station or podcast on it.
struct CoverTile: Equatable {
    /// Muted colours that sit well with the app's slate blue, as 0xRRGGBB.
    static let palette: [UInt32] = [0x2B3A55, 0x3B6E8F, 0x8A5A6B, 0x5F7A61, 0x9A7B4F, 0x6B6791]

    let label: String
    let color: UInt32

    /// A saved track knows its station only by name, so the name alone decides the colour.
    init(name: String) {
        label = Self.label(for: name)
        color = Self.palette[Self.builtInColors[name] ?? Self.hash(of: name) % Self.palette.count]
    }

    /// The name without what it says in brackets, such as a frequency. A small tile has no room for it.
    static func label(for name: String) -> String {
        let short = name
            .replacingOccurrences(of: #"\s*[(（][^)）]*[)）]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return short.isEmpty ? name : short
    }

    /// Chosen by hand, so the stations the app comes with differ from their neighbours in the list.
    private static let builtInColors: [String: Int] = [
        "BBC Radio 3": 0,
        "France Musique": 1,
        "WFMT (98.7 FM, Chicago)": 4,
        "Symphony 924": 2,
        "香港电台第四台 (RTHK Radio 4)": 5,
        "经典947 (FM 94.7)": 1,
        "Classic FM": 3,
        "WFAN Sports Radio (66 AM / 101.9 FM, New York)": 0,
        "Radio Swiss Classic": 4,
        "WQXR New York": 2
    ]

    /// FNV-1a. Swift's own `hashValue` changes every time the app starts.
    private static func hash(of name: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in name.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Int(hash)
    }
}
