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
        guard !transcriptCues.isEmpty else {
            activeCueIndex = nil
            return
        }
        // 查找当前播放时间戳对应的字幕句
        if let idx = transcriptCues.lastIndex(where: { seconds >= $0.startTime && seconds <= $0.endTime + 0.5 }) {
            if activeCueIndex != idx {
                activeCueIndex = idx
            }
        } else if let prev = transcriptCues.lastIndex(where: { $0.startTime <= seconds }) {
            if activeCueIndex != prev {
                activeCueIndex = prev
            }
        } else {
            activeCueIndex = nil
        }
    }
}
