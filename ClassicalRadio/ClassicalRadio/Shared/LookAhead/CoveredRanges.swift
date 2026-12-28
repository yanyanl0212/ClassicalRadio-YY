import Foundation

/// The stretches of an episode that have been recognised, in order and never touching.
struct CoveredRanges: Equatable {
    private(set) var ranges: [Range<Double>] = []

    /// Stretches closer than this count as one, so rounding cannot leave a sliver between two pieces.
    private static let joinTolerance = 0.05

    init(_ ranges: [Range<Double>] = []) {
        ranges.forEach { insert($0) }
    }

    mutating func insert(_ range: Range<Double>) {
        guard !range.isEmpty else { return }
        var merged = range
        var result: [Range<Double>] = []
        for existing in ranges {
            if existing.upperBound < merged.lowerBound - Self.joinTolerance
                || existing.lowerBound > merged.upperBound + Self.joinTolerance {
                result.append(existing)
            } else {
                merged = min(existing.lowerBound, merged.lowerBound)..<max(existing.upperBound, merged.upperBound)
            }
        }
        result.append(merged)
        ranges = result.sorted { $0.lowerBound < $1.lowerBound }
    }

    func range(containing time: Double) -> Range<Double>? {
        ranges.first { $0.contains(time) }
    }

    func contains(_ time: Double) -> Bool {
        range(containing: time) != nil
    }

    /// Where the first stretch that begins after `time` starts.
    func nextStart(after time: Double) -> Double? {
        ranges.first { $0.lowerBound > time }?.lowerBound
    }
}
