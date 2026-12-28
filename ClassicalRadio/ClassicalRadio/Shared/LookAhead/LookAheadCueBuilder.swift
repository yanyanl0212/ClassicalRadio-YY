import Foundation

/// Turns recognised words into caption lines.
enum LookAheadCueBuilder {
    static let pauseSeconds = 0.8
    /// Recognised speech can go on for a long time without a full stop, so a line also ends when it gets this long.
    static let maxCharacters = 120

    static func cues(from words: [TimedWord]) -> [TranscriptCue] {
        var cues: [TranscriptCue] = []
        var line: [TimedWord] = []

        for word in words where !word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let last = line.last {
                if endsSentence(last.text) || word.start - last.end >= pauseSeconds {
                    cues.append(cue(line))
                    line = []
                } else if text(of: line + [word]).count > maxCharacters {
                    // Cut after the last comma when it is in the second half, so the next line starts a phrase.
                    let comma = line.lastIndex { endsClause($0.text) }.map { $0 + 1 }
                    let cut = comma.flatMap { $0 > line.count / 2 ? $0 : nil } ?? line.count
                    cues.append(cue(Array(line[..<cut])))
                    line.removeFirst(cut)
                }
            }
            line.append(word)
        }
        if !line.isEmpty {
            cues.append(cue(line))
        }
        return cues
    }

    private static func cue(_ line: [TimedWord]) -> TranscriptCue {
        TranscriptCue(
            startTime: line.first?.start ?? 0,
            endTime: line.last.map { max($0.start, $0.end) } ?? 0,
            text: text(of: line)
        )
    }

    private static func text(of line: [TimedWord]) -> String {
        line.reduce(into: "") { text, word in
            let piece = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            text += (needsSpace(between: text, and: piece) ? " " : "") + piece
        }
    }

    private static func endsSentence(_ text: String) -> Bool {
        text.last.map { ".?!。？！".contains($0) } ?? false
    }

    private static func endsClause(_ text: String) -> Bool {
        text.last.map { ",;:，；：、".contains($0) } ?? false
    }

    /// Chinese and Japanese are written without spaces between words.
    private static func needsSpace(between left: String, and right: String) -> Bool {
        guard let last = left.unicodeScalars.last, let first = right.unicodeScalars.first else { return false }
        return !isCJK(last) && !isCJK(first)
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF: return true
        default: return false
        }
    }
}
