import Foundation

extension AudioPlayerManager {
    var hasTimedTranscript: Bool {
        !transcriptCues.isEmpty
    }

    var rawPreviousSubtitleLine: String {
        guard let currentItem else { return "" }
        if !currentItem.isLive {
            if let idx = activeCueIndex, idx > 0, idx - 1 < transcriptCues.count {
                return transcriptCues[idx - 1].text
            }
            if transcriber.isActive && !transcriber.previousSentence.isEmpty {
                return transcriber.previousSentence
            }
            return ""
        }
        if transcriber.isActive && !transcriber.previousSentence.isEmpty {
            return transcriber.previousSentence
        }
        return ""
    }

    var rawCurrentSubtitleLine: String {
        guard let currentItem else { return "" }
        if !currentItem.isLive {
            if let idx = activeCueIndex, idx < transcriptCues.count {
                return transcriptCues[idx].text
            }
            if transcriber.isActive && !transcriber.currentSentence.isEmpty {
                return transcriber.currentSentence
            }
            return ""
        }
        if transcriber.isActive && !transcriber.currentSentence.isEmpty {
            return transcriber.currentSentence
        }
        return ""
    }

    var displayedPreviousLine: String {
        isSubtitleLocked ? frozenPreviousLine : rawPreviousSubtitleLine
    }

    var displayedCurrentLine: String {
        isSubtitleLocked ? frozenCurrentLine : rawCurrentSubtitleLine
    }

    /// 独立字幕历史（仅包含播客时间轴字幕或语音识别口播字幕，绝不混入电台曲目元数据）
    var subtitleHistoryItems: [SubtitleHistoryItem] {
        guard let currentItem else { return [] }
        if !currentItem.isLive && !transcriptCues.isEmpty {
            return transcriptCues.map { cue in
                SubtitleHistoryItem(
                    timestampLabel: cue.formattedStartTime,
                    text: cue.text,
                    sourceLabel: "时间轴字幕",
                    seekTime: cue.startTime
                )
            }
        }
        // Recognised ahead of playback: every line there is, like a transcript, also those playback has not reached.
        if !currentItem.isLive, transcriber.lookAheadPlayhead != nil {
            return transcriber.lookAheadCues.map {
                SubtitleHistoryItem(cue: $0, sourceLabel: LiveStreamTranscriber.lookAheadSourceLabel)
            }
        }
        return transcriber.history
    }

    func copyAllSubtitlesToClipboard() -> String {
        copySpeechSubtitlesToClipboard(newestFirst: false)
    }

    func copySpeechSubtitlesToClipboard(newestFirst: Bool = false) -> String {
        let items = subtitleHistoryItems
        if items.isEmpty {
            if let currentItem, currentItem.isLive {
                let liveLines = [transcriber.previousSentence, transcriber.currentSentence]
                    .filter { !$0.isEmpty }
                let ordered = newestFirst ? Array(liveLines.reversed()) : liveLines
                return ordered.joined(separator: "\n")
            }
            return [displayedPreviousLine, displayedCurrentLine]
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        let ordered = newestFirst ? Array(items.reversed()) : items
        return ordered.map { "[\($0.timestampLabel)] \($0.text)" }.joined(separator: "\n")
    }

    func loadTranscript(from url: URL, for item: PlaybackItem) {
        isLoadingTranscript = true
        transcriptLoadNote = nil
        Task {
            do {
                let cues = try await TranscriptParser.fetchAndParse(from: url)
                guard self.currentItem == item else { return }
                self.transcriptCues = cues
                self.isLoadingTranscript = false
                if cues.isEmpty {
                    self.transcriptLoadNote = "字幕文件为空或格式不支持。"
                } else {
                    self.syncActiveTranscriptCue(at: self.currentTime)
                }
            } catch {
                guard self.currentItem == item else { return }
                self.isLoadingTranscript = false
                self.transcriptLoadNote = "字幕加载失败：\(error.localizedDescription)"
            }
        }
    }

    func syncActiveTranscriptCue(at seconds: Double) {
        let index = transcriptCues.activeIndex(at: seconds)
        if activeCueIndex != index {
            activeCueIndex = index
        }
    }

    /// Captions come from recognition, so the language spoken matters.
    var usesSpeechRecognition: Bool {
        guard let item = currentItem else { return false }
        return item.isLive || !(hasTimedTranscript || isLoadingTranscript)
    }

    private var hasCaptionSource: Bool {
        // A failed start leaves the transcriber inactive, and the reason must still show.
        transcriber.isActive || transcriber.healthState.canRetry || !usesSpeechRecognition || captionsRefused
    }

    var captionsAreOn: Bool {
        currentItem != nil && subtitlesEnabled && hasCaptionSource
    }

    /// On the button that picks the language: recognized captions say that nobody wrote them.
    var captionLanguageLabel: String {
        unsupportedCaptionLanguage.map(CaptionLanguagePicker.unsupportedLabel)
            ?? "\(transcriber.selectedLanguage.label) · 自动生成"
    }

    /// Takes the language saved for what starts playing.
    func loadCaptionLanguage(for item: PlaybackItem, from store: SubscriptionStore) {
        transcriber.selectedLanguage = store.speechLanguage(for: item.subscriptionID)
        unsupportedCaptionLanguage = store.unsupportedLanguage(for: item.subscriptionID)
    }

    /// Remembers the language for the station or podcast, and recognizes in it from now on if that one plays.
    /// Nil forgets the choice.
    func setCaptionLanguage(_ language: SpeechLanguage?, for subscriptionID: UUID, in store: SubscriptionStore) {
        store.setSpeechLanguage(language, for: subscriptionID)
        guard let item = currentItem, item.subscriptionID == subscriptionID else { return }
        transcriber.selectedLanguage = language ?? store.speechLanguage(for: subscriptionID)
        unsupportedCaptionLanguage = language == nil ? store.unsupportedLanguage(for: subscriptionID) : nil
        if unsupportedCaptionLanguage != nil {
            if transcriber.isActive {
                transcriber.stop()
                captionsRefused = true
            }
        } else if captionsRefused {
            captionsRefused = false
            transcriber.start(url: item.url, isLive: item.isLive)
        } else {
            transcriber.restartIfActive(url: item.url, isLive: item.isLive)
        }
    }

    /// Recognition only runs for items without their own transcript.
    func toggleCaptions() {
        guard let item = currentItem else { return }
        if captionsAreOn {
            subtitlesEnabled = false
            transcriber.stop()
            captionsRefused = false
            return
        }
        subtitlesEnabled = true
        if usesSpeechRecognition, unsupportedCaptionLanguage != nil {
            captionsRefused = true
            return
        }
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
        if captionsRefused, let item = currentItem, let language = unsupportedCaptionLanguage {
            return CaptionStatus(text: CaptionStatus.unsupportedText(language: language, item: item))
        }
        return CaptionStatus.make(
            isLoadingTranscript: isLoadingTranscript,
            hasTranscript: hasTimedTranscript,
            hasCurrentLine: !displayedCurrentLine.isEmpty,
            health: transcriber.healthState,
            needsSettings: transcriber.needsSpeechSettingsAccess,
            needsDictation: transcriber.needsDictation,
            hasPendingCaptions: transcriber.livePendingQueueCount > 0
        )
    }
}
