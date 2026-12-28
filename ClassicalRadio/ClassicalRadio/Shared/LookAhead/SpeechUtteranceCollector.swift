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
    /// Start of the last word kept, as the recogniser reported it.
    private var lastReportedStart: Double?

    /// Takes the segments of a result that ends an utterance, or of the last result.
    mutating func add(_ segments: [Segment]) {
        // The last result repeats the last utterance when that one was reported already.
        guard let last = segments.last, lastReportedStart.map({ last.start > $0 }) ?? true else { return }
        for segment in segments {
            // A word sometimes comes with time 0. No word may begin before the one ahead of it ends.
            let start = max(segment.start, words.last?.end ?? 0)
            words.append(TimedWord(text: segment.text, start: start, end: max(start, segment.start + segment.duration)))
        }
        lastReportedStart = last.start
    }
}
