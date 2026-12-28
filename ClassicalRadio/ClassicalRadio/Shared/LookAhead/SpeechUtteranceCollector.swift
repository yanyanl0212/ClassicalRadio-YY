import Foundation

/// Gathers the words of one recognition request.
/// The on-device recogniser starts its text over after every pause, so the last result holds only the last utterance.
struct SpeechUtteranceCollector {
    struct Segment {
        let text: String
        let start: Double
        let duration: Double
    }

    private(set) var words: [TimedWord] = []
    /// The latest start among the words kept, as the recogniser reported them.
    private var lastReportedStart: Double?

    /// Takes the segments of a result that ends an utterance, or of the last result.
    mutating func add(_ segments: [Segment]) {
        // The last result repeats the last utterance when that one was reported already.
        // Not the start of the last word: that one too can come with time 0.
        var starts = segments.map(\.start)
        guard let latest = starts.max(), lastReportedStart.map({ latest > $0 }) ?? true else { return }
        // A word sometimes comes with time 0. It ended where the next one begins.
        for index in starts.indices.dropLast().reversed() where starts[index] == 0 && starts[index + 1] > 0 {
            starts[index] = max(0, starts[index + 1] - segments[index].duration)
        }
        for (segment, reportedStart) in zip(segments, starts) {
            // No word may begin before the one ahead of it ends.
            let start = max(reportedStart, words.last?.end ?? 0)
            words.append(TimedWord(text: segment.text, start: start, end: max(start, reportedStart + segment.duration)))
        }
        lastReportedStart = latest
    }
}
