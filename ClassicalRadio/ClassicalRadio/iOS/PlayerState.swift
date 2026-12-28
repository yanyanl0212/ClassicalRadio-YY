import Foundation

/// What the mini bar, the player page and the captions page all read from the player.
extension AudioPlayerManager {
    /// The track a station is playing. Nil between tracks, when some stations send their own name and website.
    var shownTrackTitle: String? {
        guard let item = currentItem, item.isLive,
              let rawTitle = currentTrackTitle, TrackTitleParts(rawTitle).artist != item.title else { return nil }
        return rawTitle
    }

    /// One line under the name: the track on radio, the show for an episode.
    var nowPlayingLine: String {
        guard let item = currentItem else { return "" }
        if isBuffering {
            return "正在缓冲…"
        }
        guard item.isLive else { return item.subtitle }
        guard let rawTitle = shownTrackTitle else { return "暂时没有曲目信息" }
        let track = TrackTitleParts(rawTitle)
        return [track.title, track.artist].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Captions

    /// Captions come from recognition, so the language spoken matters.
    var usesSpeechRecognition: Bool {
        guard let item = currentItem else { return false }
        return item.isLive || !(hasTimedTranscript || isLoadingTranscript)
    }

    private var hasCaptionSource: Bool {
        // A failed start leaves the transcriber inactive, and the reason must still show.
        transcriber.isActive || transcriber.healthState.canRetry || !usesSpeechRecognition
    }

    var captionsAreOn: Bool {
        currentItem != nil && subtitlesEnabled && hasCaptionSource
    }

    /// Recognition only runs for items without their own transcript.
    func toggleCaptions() {
        guard let item = currentItem else { return }
        if captionsAreOn {
            subtitlesEnabled = false
            transcriber.stop()
            return
        }
        subtitlesEnabled = true
        if !hasCaptionSource {
            transcriber.start(url: item.url, isLive: item.isLive)
        }
    }

    var captionLines: [CaptionLine] {
        guard let item = currentItem else { return [] }
        if !usesSpeechRecognition {
            return CaptionLine.lines(cues: transcriptCues, activeIndex: activeCueIndex)
        }
        if let playhead = transcriber.lookAheadPlayhead {
            return CaptionLine.lines(
                cues: transcriber.lookAheadCues,
                activeIndex: playhead.activeIndex,
                activeIsCurrent: playhead.isRecognized
            )
        }
        return CaptionLine.lines(
            history: transcriber.history,
            current: transcriber.currentSentence,
            position: item.isLive ? nil : transcriber.activeSentenceAnchorTime ?? currentTime
        )
    }

    var captionStatus: CaptionStatus? {
        CaptionStatus.make(
            isLoadingTranscript: isLoadingTranscript,
            hasTranscript: hasTimedTranscript,
            hasCurrentLine: !displayedCurrentLine.isEmpty,
            health: transcriber.healthState,
            needsSettings: transcriber.needsSpeechSettingsAccess,
            hasPendingCaptions: transcriber.livePendingQueueCount > 0
        )
    }
}
