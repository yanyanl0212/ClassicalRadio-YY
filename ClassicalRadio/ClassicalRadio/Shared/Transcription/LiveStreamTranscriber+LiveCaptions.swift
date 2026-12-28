import Foundation

extension LiveStreamTranscriber {
    // MARK: - 仅电台直播：延迟显示队列与严格防重复入队逻辑

    func startLiveDisplayQueueTimer() {
        liveDisplayTimer?.invalidate()
        liveDisplayTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.flushMaturedLiveCaptions()
            }
        }
    }

    func clearLiveDisplayQueue() {
        liveDisplayTimer?.invalidate()
        liveDisplayTimer = nil
        liveDisplayQueue.removeAll()
        livePendingQueueCount = 0
        livePendingLatestRaw = ""
        liveLastEnqueuedDisplayText = ""
    }

    private func enqueueLiveCaption(text: String, shouldArchive: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.isNoiseOrFiller(trimmed, isLive: true) else { return }

        let now = Date()
        let entry = PendingLiveCaption(
            text: trimmed,
            shouldArchive: shouldArchive,
            recognizedAt: now,
            stationSessionID: liveStationSessionID
        )

        if liveDelaySeconds <= 0.1 {
            presentLiveCaption(entry)
            return
        }

        // 若队尾是同属未定稿展示项（非归档）且时间间隔极短，直接覆盖队尾减少冗余跳动
        if !shouldArchive,
           let last = liveDisplayQueue.last,
           !last.shouldArchive,
           now.timeIntervalSince(last.recognizedAt) < livePartialUpdateInterval {
            liveDisplayQueue[liveDisplayQueue.count - 1] = entry
        } else {
            liveDisplayQueue.append(entry)
            if liveDisplayQueue.count > 120 {
                liveDisplayQueue.removeFirst(liveDisplayQueue.count - 120)
            }
        }
        livePendingQueueCount = liveDisplayQueue.count
    }

    func flushMaturedLiveCaptions() {
        guard isActive, currentIsLive, !isPausedForPlayback else { return }
        calibrateFirstLiveDelayIfNeeded()
        let now = Date()
        let delay = max(0.0, liveDelaySeconds)
        var consumedCount = 0

        for entry in liveDisplayQueue {
            guard entry.stationSessionID == liveStationSessionID else {
                consumedCount += 1
                continue
            }
            if now.timeIntervalSince(entry.recognizedAt) >= delay {
                presentLiveCaption(entry)
                consumedCount += 1
            } else {
                break
            }
        }

        if consumedCount > 0 {
            liveDisplayQueue.removeFirst(consumedCount)
            livePendingQueueCount = liveDisplayQueue.count
        }
    }

    private func presentLiveCaption(_ entry: PendingLiveCaption) {
        guard entry.stationSessionID == liveStationSessionID else { return }
        applyCurrentSentence(entry.text)
        if entry.shouldArchive {
            archiveLiveWithStrictDeduplication(entry.text)
        }
    }

    /// 仅电台直播使用：
    /// 1. 严禁把 partialResults 反复循环写入 history；
    /// 2. 通过 liveCommittedSegmentCount 精确记录已提交段数，每段完成时仅入队归档一次；
    /// 3. 所有展示与归档统一走延迟队列（liveDisplayQueue），消除比耳朵快 10~15 秒的抢跑。
    func handleLiveIncomingTranscript(_ raw: String, isFinal: Bool) {
        if raw != pendingRawText {
            lastPartialChangeAt = Date()
        }
        pendingRawText = raw

        let segments = Self.splitIntoReadableSegments(
            raw,
            maxLength: maxLiveCardLength,
            splitOnClausePunctuation: true
        ).filter { !Self.isNoiseOrFiller($0, isLive: true) }
        guard let latest = segments.last else { return }

        // 仅提交“刚刚结束的新段落”（下标从 liveCommittedSegmentCount 到 segments.count - 2），绝不回头重扫旧段落！
        if segments.count > liveCommittedSegmentCount + 1 {
            let startIdx = liveCommittedSegmentCount
            let endIdx = segments.count - 1
            for idx in startIdx..<endIdx {
                let completed = segments[idx]
                let norm = Self.normalizeForComparison(completed)
                if !norm.isEmpty && norm != liveLastCommittedNormalizedInTask {
                    liveLastCommittedNormalizedInTask = norm
                    enqueueLiveCaption(text: completed, shouldArchive: true)
                }
            }
            liveCommittedSegmentCount = endIdx
        }

        livePendingLatestRaw = latest
        let endedWithPunctuation = latest.last.map { ".?!。？！".contains($0) } ?? false

        if isFinal || endedWithPunctuation {
            throttleWorkItem?.cancel()
            throttleWorkItem = nil
            pauseCommitWorkItem?.cancel()
            pauseCommitWorkItem = nil

            let norm = Self.normalizeForComparison(latest)
            if !norm.isEmpty && norm != liveLastCommittedNormalizedInTask {
                liveLastCommittedNormalizedInTask = norm
                liveLastEnqueuedDisplayText = latest
                enqueueLiveCaption(text: latest, shouldArchive: true)
            }
            liveCommittedSegmentCount = segments.count
            return
        }

        // 防极短单词碎片抖动
        if Self.isJitteryShortFragment(latest) && !liveLastEnqueuedDisplayText.isEmpty {
            scheduleLiveNaturalPauseCommit()
            return
        }

        scheduleLiveNaturalPauseCommit()

        // 未定稿结果仅用于主字幕框平滑展示（shouldArchive: false），绝不写入历史记录！
        let elapsed = Date().timeIntervalSince(lastDisplayUpdate)
        if elapsed >= livePartialUpdateInterval {
            if latest != liveLastEnqueuedDisplayText {
                liveLastEnqueuedDisplayText = latest
                enqueueLiveCaption(text: latest, shouldArchive: false)
                lastDisplayUpdate = Date()
            }
        } else if throttleWorkItem == nil {
            let delay = max(0.12, livePartialUpdateInterval - elapsed)
            let gen = sessionGeneration
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.isActive, self.currentIsLive, self.sessionGeneration == gen else { return }
                    self.throttleWorkItem = nil
                    let text = self.livePendingLatestRaw
                    if !text.isEmpty,
                       !Self.isJitteryShortFragment(text) || self.liveLastEnqueuedDisplayText.isEmpty,
                       text != self.liveLastEnqueuedDisplayText {
                        self.liveLastEnqueuedDisplayText = text
                        self.enqueueLiveCaption(text: text, shouldArchive: false)
                        self.lastDisplayUpdate = Date()
                    }
                }
            }
            throttleWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func scheduleLiveNaturalPauseCommit() {
        pauseCommitWorkItem?.cancel()
        let gen = sessionGeneration
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive, self.currentIsLive, self.sessionGeneration == gen else { return }
                if Date().timeIntervalSince(self.lastPartialChangeAt) >= self.naturalPauseCommitInterval - 0.1 {
                    self.commitLiveTrailingSentenceIfNeeded()
                }
            }
        }
        pauseCommitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + naturalPauseCommitInterval, execute: work)
    }

    func commitLiveTrailingSentenceIfNeeded() {
        let candidate = livePendingLatestRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !Self.isNoiseOrFiller(candidate, isLive: true) else { return }
        let norm = Self.normalizeForComparison(candidate)
        guard !norm.isEmpty, norm != liveLastCommittedNormalizedInTask else { return }
        liveLastCommittedNormalizedInTask = norm
        enqueueLiveCaption(text: candidate, shouldArchive: true)
    }

    /// 仅电台直播使用：与最近 10 条历史严格比对去重（标准化去标点/空格，相同或包含/高重合时跳过或就地更新最后一条）
    private func archiveLiveWithStrictDeduplication(_ rawSentence: String) {
        let sentence = rawSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, !Self.isNoiseOrFiller(sentence, isLive: true) else { return }

        let normNew = Self.normalizeForComparison(sentence)
        guard normNew.count >= 4 else { return }

        let checkCount = min(history.count, 10)
        if checkCount > 0 {
            for offset in 1...checkCount {
                let idx = history.count - offset
                let existing = history[idx]
                let normOld = Self.normalizeForComparison(existing.text)

                // 1. 完全相同，或已有记录包含新句 -> 直接跳过
                if normNew == normOld || normOld.contains(normNew) {
                    return
                }

                // 2. 新句包含旧句：若就是最后一条则原地更新成更完整的句子，否则视为重复片段直接跳过
                if normNew.contains(normOld) {
                    if idx == history.count - 1 {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: nil
                        )
                    }
                    return
                }

                // 3. 词级/二元组重合度 >= 65% -> 高度重合，绝不重复追加
                let overlap = Self.wordOverlapRatio(normOld, normNew)
                if overlap >= 0.65 {
                    if idx == history.count - 1 && sentence.count > existing.text.count {
                        history[idx] = SubtitleHistoryItem(
                            id: existing.id,
                            timestampLabel: existing.timestampLabel,
                            text: sentence,
                            sourceLabel: existing.sourceLabel,
                            seekTime: nil
                        )
                    }
                    return
                }
            }
        }

        history.append(
            SubtitleHistoryItem(
                timestampLabel: Self.wallClockString(),
                text: sentence,
                sourceLabel: isUsingOnDevice ? "设备端识别" : "实时转写",
                seekTime: nil
            )
        )
        if history.count > 200 {
            history.removeFirst(history.count - 200)
        }
    }
}
