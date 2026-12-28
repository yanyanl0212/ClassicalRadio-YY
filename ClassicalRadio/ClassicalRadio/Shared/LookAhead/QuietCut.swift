import Foundation

/// Finds where to cut audio between two recognition requests, so that no word is split.
enum QuietCut {
    /// 0.3 s of 16 kHz audio: shorter than the pause between two sentences, longer than the gap inside a word.
    static let speechWindow = 4800

    /// The middle of the quietest window that lies in `searchRange`. Offsets count samples.
    static func offset(in samples: [Float], searchRange: Range<Int>, window: Int) -> Int {
        let range = searchRange.clamped(to: 0..<samples.count)
        guard window > 0, range.count >= window else { return range.upperBound }

        var best = range.lowerBound
        var lowestEnergy = Float.infinity
        for start in stride(from: range.lowerBound, through: range.upperBound - window, by: max(1, window / 3)) {
            let energy = samples[start..<start + window].reduce(0) { $0 + $1 * $1 }
            if energy < lowestEnergy {
                lowestEnergy = energy
                best = start
            }
        }
        return best + window / 2
    }
}
