import Foundation

/// Podcast captions recognised ahead of playback from the downloaded file.
/// While this runs there is no recognition task in step with playback: a device runs only one at a time.
extension LiveStreamTranscriber {
    static let lookAheadSourceLabel = "设备端识别"

    func startLookAhead(_ session: LookAheadSession) {
        session.onUpdate = { [weak self] in self?.refreshLookAhead() }
        session.onFailure = { [weak self] in self?.fallBackFromLookAhead() }
        lookAheadSession = session
        isUsingOnDevice = true
        refreshLookAhead()
    }

    /// Moves the captions to where playback is, and recognises more when playback gets near the end of them.
    func playbackTimeChanged(_ position: Double) {
        guard isActive, let session = lookAheadSession else { return }
        let cues = session.transcript.cues
        let playhead = session.transcript.playhead(at: position, duration: session.duration)
        // Lines are only ever added, so the count tells whether there are new ones.
        let hasNewCues = cues.count != lookAheadCues.count
        if hasNewCues {
            lookAheadCues = cues
        }
        if hasNewCues || playhead != lookAheadPlayhead {
            lookAheadPlayhead = playhead
            showLookAheadLines(upTo: playhead, in: cues)
        }

        // A recognition that is running finishes during a pause, but no new one starts.
        if !isPausedForPlayback {
            session.schedule(at: position)
        }

        let health: TranscriberHealthState
        if isPausedForPlayback {
            health = .paused
        } else if playhead.isRecognized {
            health = .listening(onDevice: true)
        } else if session.isWaitingToCool {
            health = .preparing("设备有点热，稍后接着识别")
        } else {
            health = .preparing("正在识别接下来的内容…")
        }
        if health != healthState {
            updateHealth(health)
        }
    }

    func refreshLookAhead() {
        playbackTimeChanged(playbackTimeProvider?() ?? 0)
    }

    /// Stops recognising ahead. The lines stay on disk for the next time.
    func endLookAhead() {
        lookAheadSession?.cancel()
        lookAheadSession = nil
        lookAheadCues = []
        lookAheadPlayhead = nil
    }

    private func fallBackFromLookAhead() {
        endLookAhead()
        podcastUsesRealTime = true
        clearTransientSentences()
        guard isActive, !isPausedForPlayback, let url = currentURL else { return }
        beginRecognitionPipeline(url: url, isLive: false)
    }

    /// Views that know nothing of look-ahead read the sentences and the history, so those follow playback too.
    private func showLookAheadLines(upTo playhead: LookAheadPlayhead, in cues: [TranscriptCue]) {
        let spoken = playhead.activeIndex.map { cues[...$0] } ?? []
        history = spoken.map { SubtitleHistoryItem(cue: $0, sourceLabel: Self.lookAheadSourceLabel) }
        // In audio not recognised yet, the last line is something said earlier.
        currentSentence = playhead.isRecognized ? spoken.last?.text ?? "" : ""
        previousSentence = (playhead.isRecognized ? spoken.dropLast().last : spoken.last)?.text ?? ""
    }
}
