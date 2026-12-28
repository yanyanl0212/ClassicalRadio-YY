import Foundation

/// One sentence on the captions page. An official transcript and recognized speech both become these.
struct CaptionLine: Identifiable, Equatable {
    enum Phase {
        case past
        case current
        case upcoming
    }

    let id: UUID
    /// Clock time on radio, position in the episode for a podcast.
    let time: String
    let text: String
    /// Nil where playback cannot jump, as on live radio.
    let seekTime: Double?
    let phase: Phase
}

extension CaptionLine {
    /// A sentence still being recognized has no history entry of its own yet.
    private static let pendingID = UUID()

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// - Parameter activeIsCurrent: False when playback has moved past the active line into audio without lines yet.
    static func lines(cues: [TranscriptCue], activeIndex: Int?, activeIsCurrent: Bool = true) -> [CaptionLine] {
        cues.enumerated().map { index, cue in
            let phase: Phase
            if let activeIndex, index <= activeIndex {
                phase = index == activeIndex && activeIsCurrent ? .current : .past
            } else {
                phase = .upcoming
            }
            return CaptionLine(
                id: cue.id,
                time: cue.formattedStartTime,
                text: cue.text,
                seekTime: cue.startTime,
                phase: phase
            )
        }
    }

    /// - Parameter position: Where in the episode the current sentence began. Nil on live radio.
    static func lines(
        history: [SubtitleHistoryItem],
        current: String,
        position: Double?,
        now: Date = Date()
    ) -> [CaptionLine] {
        var lines = history.map { item in
            CaptionLine(
                id: item.id,
                // Radio labels carry seconds, which a clock time on this page does not need.
                time: item.seekTime == nil ? String(item.timestampLabel.prefix(5)) : item.timestampLabel,
                text: item.text,
                seekTime: item.seekTime,
                phase: .past
            )
        }
        guard !current.isEmpty else { return lines }

        // The history keeps a sentence while it is still being spoken, so the two often overlap.
        if let last = lines.last, last.text.contains(current) || current.contains(last.text) {
            lines[lines.count - 1] = CaptionLine(
                id: last.id,
                time: last.time,
                text: current.count > last.text.count ? current : last.text,
                seekTime: last.seekTime,
                phase: .current
            )
        } else if let position {
            let cue = TranscriptCue(startTime: position, endTime: position, text: current)
            lines.append(
                CaptionLine(id: pendingID, time: cue.formattedStartTime, text: current, seekTime: position, phase: .current)
            )
        } else {
            lines.append(
                CaptionLine(
                    id: pendingID,
                    time: clockFormatter.string(from: now),
                    text: current,
                    seekTime: nil,
                    phase: .current
                )
            )
        }
        return lines
    }
}

/// Whether the captions page keeps up with what is being said.
struct CaptionFollow: Equatable {
    private(set) var isFollowing = true

    mutating func userScrolled() {
        isFollowing = false
    }

    mutating func resume() {
        isFollowing = true
    }

    /// The line to keep in view: the current one, or else the last one spoken. Nil while the user browses.
    func target(in lines: [CaptionLine]) -> CaptionLine.ID? {
        guard isFollowing else { return nil }
        return (lines.last { $0.phase != .upcoming } ?? lines.first)?.id
    }

    /// The line a browsing user would play from: the one whose middle is nearest `y`.
    static func line(nearest y: CGFloat, among middles: [CaptionLine.ID: CGFloat]) -> CaptionLine.ID? {
        middles.min { abs($0.value - y) < abs($1.value - y) }?.key
    }
}

/// Shown in place of the current sentence when there is none, or when recognition has stopped.
struct CaptionStatus: Equatable {
    let text: String
    var isListening = false
    var canRetry = false
    var needsSettings = false

    static func make(
        isLoadingTranscript: Bool,
        hasTranscript: Bool,
        hasCurrentLine: Bool,
        health: TranscriberHealthState,
        needsSettings: Bool,
        hasPendingCaptions: Bool
    ) -> CaptionStatus? {
        if isLoadingTranscript {
            return CaptionStatus(text: "正在加载字幕…")
        }
        if !hasTranscript, health.canRetry {
            return CaptionStatus(
                text: health.detailText ?? health.badgeTitle,
                canRetry: true,
                needsSettings: needsSettings
            )
        }
        if hasCurrentLine {
            return nil
        }
        if hasTranscript {
            return CaptionStatus(text: "正在听", isListening: true)
        }
        switch health {
        case .preparing(let message):
            return CaptionStatus(text: message)
        case .paused:
            return CaptionStatus(text: health.badgeTitle)
        case .silenceOrMusic:
            return CaptionStatus(text: "正在放音乐，主持人说话时会出现字幕")
        case .idle, .listening, .stalled, .interrupted:
            if hasPendingCaptions {
                return CaptionStatus(text: "字幕马上出来…")
            }
            return CaptionStatus(text: "正在听", isListening: true)
        }
    }
}

/// What the listener reports when captions and sound do not line up on live radio.
enum CaptionSyncFix {
    case tooEarly
    case tooLate

    /// Captions that come too early need a longer delay, late ones a shorter one.
    @MainActor
    var delayChange: Double {
        switch self {
        case .tooEarly: return LiveStreamTranscriber.liveDelayStep
        case .tooLate: return -LiveStreamTranscriber.liveDelayStep
        }
    }

    /// How much later than recognized the captions show, in the listener's words.
    static func delayText(seconds: Double) -> String {
        String(format: "延后 %g 秒", seconds)
    }
}

extension LiveStreamTranscriber {
    func canApply(_ fix: CaptionSyncFix) -> Bool {
        switch fix {
        case .tooEarly: return canIncreaseLiveDelay
        case .tooLate: return canDecreaseLiveDelay
        }
    }

    func apply(_ fix: CaptionSyncFix) {
        adjustLiveDelay(by: fix.delayChange)
    }
}
