import Foundation

/// A stretch of an episode to recognise.
struct LookAheadBlock: Equatable {
    let range: Range<Double>
    /// Where to look for a quiet moment to end at instead, so that the cut does not split a word.
    /// Nil when the stretch has to end exactly where it does.
    let quietEndSearch: Range<Double>?
}

/// A recognition that is under way.
struct LookAheadRun: Equatable {
    let range: Range<Double>
    /// Everything before this is recognised.
    var cursor: Double
}

/// Decides which stretch of an episode to recognise next.
enum LookAheadPlanner {
    static let blockSeconds = 600.0
    /// A short first stretch, so that captions show soon after a start or a jump.
    static let firstBlockSeconds = 45.0
    /// The next stretch starts when playback is this close to the end of what is recognised.
    static let refillMarginSeconds = 120.0
    /// Audio this far past where a running recognition has got is not left to it: it would take too long to get there.
    /// Playback alone does not get that far ahead of it, because a stretch starts `refillMarginSeconds` early at most.
    static let runningReachSeconds = 120.0
    private static let quietEndSearchSeconds = 15.0
    private static let shortestBlockSeconds = 0.5

    /// Nil when nothing should start now.
    /// - Parameter running: The recognition that is running, or nil when none is.
    static func nextBlock(
        position: Double,
        duration: Double,
        covered: CoveredRanges,
        running: LookAheadRun?
    ) -> LookAheadBlock? {
        let position = max(0, position)
        let coveredHere = covered.range(containing: position)
        let start = coveredHere?.upperBound ?? position
        guard start - position <= refillMarginSeconds, duration - start >= shortestBlockSeconds else { return nil }
        if let running, running.range.contains(start), start <= running.cursor + runningReachSeconds {
            return nil
        }

        let end = start + (coveredHere == nil ? firstBlockSeconds : blockSeconds)
        // Up to the end of the episode, or to audio that is recognised already, there is nothing to choose.
        let limit = min(duration, covered.nextStart(after: start) ?? .infinity)
        guard end < limit else { return LookAheadBlock(range: start..<limit, quietEndSearch: nil) }
        return LookAheadBlock(range: start..<end, quietEndSearch: end - quietEndSearchSeconds..<end)
    }
}
