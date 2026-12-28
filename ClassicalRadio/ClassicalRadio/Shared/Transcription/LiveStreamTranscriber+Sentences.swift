import Foundation

extension LiveStreamTranscriber {
    // MARK: - 句子级展示、自然停顿切分与相似度去重

    func handleIncomingTranscript(_ raw: String, isFinal: Bool) {
        if raw != pendingRawText {
            lastPartialChangeAt = Date()
        }
        pendingRawText = raw

        let segmentLimit = currentIsLive ? maxLiveCardLength : maxCardLength
        let segments = Self.splitIntoReadableSegments(
            raw,
            maxLength: segmentLimit,
            splitOnClausePunctuation: currentIsLive
        ).filter { !Self.isNoiseOrFiller($0, isLive: currentIsLive) }
        guard let latest = segments.last else { return }

        // 先把前面已经完整的句子逐一去重归档（保证不漏句，也不重复刷屏）
        if segments.count >= 2 {
            for idx in 0..<(segments.count - 1) {
                archiveWithDeduplication(segments[idx])
            }
        }

        let endedWithPunctuation = latest.last.map { ".?!。？！".contains($0) } ?? false
        if isFinal || endedWithPunctuation {
            throttleWorkItem?.cancel()
            throttleWorkItem = nil
            pauseCommitWorkItem?.cancel()
            pauseCommitWorkItem = nil
            applyCurrentSentence(latest)
            archiveWithDeduplication(latest)
            activeSentenceAnchorTime = playbackTimeProvider?()
            return
        }

        // 电台直播防跳字抖动：若当前只是一个刚开始蹦出的极短单词碎片且尚未结束，先短暂等待合并再刷新主卡片
        if currentIsLive && Self.isJitteryShortFragment(latest) && currentSentence.isEmpty == false {
            scheduleNaturalPauseCommit()
            return
        }

        // 重置自然停顿切分定时器：如果 1.8 秒内没有新词进来，说明说话人停顿了，自动归档这一小段
        scheduleNaturalPauseCommit()

        let activeInterval = currentIsLive ? livePartialUpdateInterval : partialUpdateInterval
        let elapsed = Date().timeIntervalSince(lastDisplayUpdate)
        if elapsed >= activeInterval {
            applyCurrentSentence(latest)
        } else if throttleWorkItem == nil {
            let delay = max(0.08, activeInterval - elapsed)
            let gen = sessionGeneration
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.throttleWorkItem = nil
                    let limit = self.currentIsLive ? self.maxLiveCardLength : self.maxCardLength
                    let currentList = Self.splitIntoReadableSegments(
                        self.pendingRawText,
                        maxLength: limit,
                        splitOnClausePunctuation: self.currentIsLive
                    ).filter { !Self.isNoiseOrFiller($0, isLive: self.currentIsLive) }
                    if let currentLatest = currentList.last,
                       !(self.currentIsLive && Self.isJitteryShortFragment(currentLatest) && !self.currentSentence.isEmpty) {
                        self.applyCurrentSentence(currentLatest)
                    }
                }
            }
            throttleWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func scheduleNaturalPauseCommit() {
        pauseCommitWorkItem?.cancel()
        let gen = sessionGeneration
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive, self.sessionGeneration == gen else { return }
                if Date().timeIntervalSince(self.lastPartialChangeAt) >= self.naturalPauseCommitInterval - 0.1 {
                    self.commitCurrentSentenceIfNeeded()
                }
            }
        }
        pauseCommitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + naturalPauseCommitInterval, execute: work)
    }

    func commitCurrentSentenceIfNeeded() {
        let trimmed = currentSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.isNoiseOrFiller(trimmed, isLive: currentIsLive) else { return }
        archiveWithDeduplication(trimmed)
    }

    func applyCurrentSentence(_ sentence: String) {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if trimmed != currentSentence {
            if currentSentence.isEmpty {
                activeSentenceAnchorTime = playbackTimeProvider?()
            } else if !Self.isHighlySimilarOrRelated(currentSentence, trimmed) {
                // 一旦检测到新句子开始，立刻将旧句移至淡色上一句，并用新句替换高亮区
                previousSentence = currentSentence
                activeSentenceAnchorTime = playbackTimeProvider?()
            }
            currentSentence = trimmed
            lastDisplayUpdate = Date()
            updateHealth(.listening(onDevice: isUsingOnDevice))
        }
    }

    /// 相似度 / 前缀包含去重：
    /// - 若新句与最后一条高度重合，或新句包含旧句（说话人在继续补全同一句），则就地更新最后一条；
    /// - 若旧句已经包含新句（轮换/停顿后的尾部残留片段），直接跳过；
    /// - 同时检查最近 3 条历史，防止同一段开场白反复写入。
    private func archiveWithDeduplication(_ rawSentence: String) {
        let sentence = rawSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, !Self.isNoiseOrFiller(sentence, isLive: currentIsLive) else { return }

        let normNew = Self.normalizeForComparison(sentence)
        guard normNew.count >= 3 else { return }

        // 检查最近 3 条历史，若高度重复则合并或跳过
        let checkCount = min(history.count, 3)
        if checkCount > 0 {
            for offset in 1...checkCount {
                let idx = history.count - offset
                let existing = history[idx]
                let normOld = Self.normalizeForComparison(existing.text)

                // 完全相同，或旧条已经完整包含新句 -> 忽略
                if normNew == normOld || normOld.contains(normNew) {
                    return
                }

                // 新句是旧条的前缀扩展（例如把不完整句补全成完整句）-> 仅当是最新一条时就地替换，否则跳过
                if normNew.contains(normOld) {
                    if idx == history.count - 1 {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: existing.seekTime
                        )
                    }
                    return
                }

                // 词级重合度 >= 72% -> 视为同一句的轻微改写，就地更新最新一条而非新增卡片
                let overlap = Self.wordOverlapRatio(normOld, normNew)
                if overlap >= 0.72 {
                    if idx == history.count - 1 && sentence.count >= existing.text.count {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: existing.seekTime
                        )
                    }
                    return
                }
            }
        }

        let seekSeconds: Double?
        let timeLabel: String
        if currentIsLive {
            seekSeconds = nil
            timeLabel = Self.wallClockString()
        } else {
            let t = max(0, activeSentenceAnchorTime ?? (playbackTimeProvider?() ?? 0))
            seekSeconds = t
            timeLabel = Self.formatPlaybackTime(t)
        }

        history.append(
            SubtitleHistoryItem(
                timestampLabel: timeLabel,
                text: sentence,
                sourceLabel: isUsingOnDevice ? "设备端识别" : "实时转写",
                seekTime: seekSeconds
            )
        )
        if history.count > 200 {
            history.removeFirst(history.count - 200)
        }
    }
}
