import Foundation

/// Where playback is among the recognised lines.
struct LookAheadPlayhead: Equatable {
    /// The last line that has begun. Nil before the first one.
    let activeIndex: Int?
    /// False while playback is in audio that has not been recognised yet.
    let isRecognized: Bool
}

/// The lines recognised so far for one episode in one language.
struct LookAheadTranscript: Equatable {
    private(set) var cues: [TranscriptCue] = []
    private(set) var covered = CoveredRanges()

    /// Adds what was recognised in `range`. Audio that is covered already keeps the lines it has, and so their ids.
    mutating func merge(_ newCues: [TranscriptCue], covering range: Range<Double>) {
        for cue in newCues where !covered.contains(cue.startTime) {
            let index = cues.firstIndex { $0.startTime > cue.startTime } ?? cues.count
            cues.insert(cue, at: index)
        }
        covered.insert(range)
    }

    func playhead(at position: Double, duration: Double) -> LookAheadPlayhead {
        LookAheadPlayhead(
            activeIndex: cues.lastIndex { $0.startTime <= position },
            // The player can report a length slightly past the end of the file.
            isRecognized: covered.contains(position) || position >= duration - 0.5
        )
    }
}
