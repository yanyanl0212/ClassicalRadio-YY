import Foundation
import Speech

extension LiveStreamTranscriber {
    func createRecognitionTask(
        restartHandler: @escaping () -> Void
    ) -> (SFSpeechAudioBufferRecognitionRequest, UUID)? {
        // 确保同一时间绝对只有一个活跃的 SFSpeechRecognitionTask
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        restartWorkItem?.cancel()
        restartWorkItem = nil

        let gen = UUID()
        sessionGeneration = gen
        sessionStartedAt = Date()
        lastSpeechActivityAt = Date()
        lastPartialChangeAt = Date()
        lastAudioFeedAt = Date()
        pendingRawText = ""
        liveCommittedSegmentCount = 0
        liveLastCommittedNormalizedInTask = ""
        livePendingLatestRaw = ""
        liveLastEnqueuedDisplayText = ""
        activeSentenceAnchorTime = playbackTimeProvider?()

        let locale = Locale(identifier: selectedLanguage.rawValue)
        guard let recognizer = SFSpeechRecognizer(locale: locale) else {
            updateHealth(.interrupted("系统不支持 \(selectedLanguage.label) 语音识别。"))
            return nil
        }
        guard recognizer.isAvailable else {
            updateHealth(.interrupted("\(selectedLanguage.label) 语音识别当前不可用，请检查网络或下载系统语言包。"))
            return nil
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if #available(macOS 13.0, iOS 16.0, *) {
            request.addsPunctuation = true
        }
        // 仅电台直播注入古典乐专有名词与当前曲目上下文，降低作曲家/乐团谐音误识别
        if currentIsLive {
            let dynamicHints = liveContextualHintsProvider?() ?? []
            request.contextualStrings = Array(Set(dynamicHints + Self.classicalContextualVocabulary))
        }
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
            isUsingOnDevice = true
        } else {
            isUsingOnDevice = false
        }

        recognitionRequest = request

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.isActive, self.sessionGeneration == gen else { return }

                if let result {
                    self.consecutiveErrorCount = 0
                    let raw = result.bestTranscription.formattedString
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !raw.isEmpty {
                        self.lastSpeechActivityAt = Date()
                        if self.currentIsLive {
                            self.handleLiveIncomingTranscript(raw, isFinal: result.isFinal)
                        } else {
                            self.handleIncomingTranscript(raw, isFinal: result.isFinal)
                        }
                    }

                    if result.isFinal {
                        if self.currentIsLive {
                            self.commitLiveTrailingSentenceIfNeeded()
                        } else {
                            self.commitCurrentSentenceIfNeeded()
                        }
                        self.scheduleRestart(delay: 0.25, generation: gen, action: restartHandler)
                    }
                }

                if let error {
                    let nsError = error as NSError
                    // 216 / 301 = 主动取消
                    if nsError.code == 216 || nsError.code == 301 {
                        return
                    }
                    // 1110 = 暂时未检测到语音（纯音乐/静音段）
                    if nsError.code == 1110 {
                        if self.currentIsLive {
                            self.commitLiveTrailingSentenceIfNeeded()
                            if self.liveDisplayQueue.isEmpty {
                                self.currentSentence = ""
                                self.updateHealth(.silenceOrMusic)
                            }
                        } else {
                            self.commitCurrentSentenceIfNeeded()
                            self.currentSentence = ""
                            self.updateHealth(.silenceOrMusic)
                        }
                        self.scheduleRestart(delay: 0.6, generation: gen, action: restartHandler)
                    } else {
                        self.handleTaskError(error, generation: gen, recoverable: true)
                    }
                }
            }
        }

        return (request, gen)
    }

    // MARK: - 看门狗与自动安全重建（防止卡死）

    func startWatchdog(generation gen: UUID) {
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive, !self.isPausedForPlayback, self.sessionGeneration == gen else {
                    return
                }
                guard self.playbackPlayingProvider?() != false else { return }

                let now = Date()
                let sessionAge = now.timeIntervalSince(self.sessionStartedAt)
                let sinceSpeech = now.timeIntervalSince(self.lastSpeechActivityAt)

                // 1. 主动在 42 秒处安全轮换，避免撞到苹果 Speech 框架 60 秒硬超时导致静默卡死
                if sessionAge >= self.proactiveRotateSeconds {
                    if self.currentIsLive {
                        self.commitLiveTrailingSentenceIfNeeded()
                    } else {
                        self.commitCurrentSentenceIfNeeded()
                    }
                    self.rotateOrRecoverRecognition()
                    return
                }

                // 2. 电台直播在纯音乐时段，音频流正常推送但无人声：克制提示“音乐播放中 · 暂无口播”，不误报卡死
                if self.currentIsLive {
                    let sinceAudio = now.timeIntervalSince(self.lastAudioFeedAt)
                    if sinceAudio < 4.5 && sinceSpeech >= self.liveMusicQuietThresholdSeconds {
                        self.commitLiveTrailingSentenceIfNeeded()
                        // 仅当延迟队列也全部播放完毕后才切到纯音乐安静态，避免把尚未播完的延迟字幕提前清空
                        if self.liveDisplayQueue.isEmpty && self.healthState != .silenceOrMusic {
                            self.currentSentence = ""
                            self.updateHealth(.silenceOrMusic)
                        }
                        return
                    }
                    if sinceAudio >= self.stallThresholdSeconds {
                        self.commitLiveTrailingSentenceIfNeeded()
                        self.updateHealth(.stalled("电台音频流暂时中断，正在自动重连识别…"))
                        self.rotateOrRecoverRecognition()
                    }
                    return
                }

                // 3. 播客模式：超过 10 秒没有收到任何新识别结果：标记状态并自动重建任务
                if sinceSpeech >= self.stallThresholdSeconds {
                    self.commitCurrentSentenceIfNeeded()
                    self.updateHealth(.stalled("超过 \(Int(sinceSpeech)) 秒无新语音结果，正在自动重建识别任务…"))
                    self.rotateOrRecoverRecognition()
                }
            }
        }
    }

    func handleTaskError(_ error: Error, generation gen: UUID, recoverable: Bool) {
        guard isActive, sessionGeneration == gen else { return }
        let failure = CaptionFailure(error)
        print("[ClassicalRadio][Captions] \(error)")
        if currentIsLive {
            commitLiveTrailingSentenceIfNeeded()
        } else {
            commitCurrentSentenceIfNeeded()
        }
        consecutiveErrorCount += 1

        if failure == .dictationOff {
            // Trying again changes nothing until the user turns it on.
            teardownActiveRecognitionPipeline(keepActiveFlag: true)
            needsDictation = true
            updateHealth(.interrupted(failure.text))
        } else if recoverable && consecutiveErrorCount <= 4 {
            let backoff = min(Double(consecutiveErrorCount) * 1.2, 4.0)
            updateHealth(.stalled("\(failure.text)，正在重连…"))
            scheduleRestart(delay: backoff, generation: gen) { [weak self] in
                self?.rotateOrRecoverRecognition()
            }
        } else {
            teardownActiveRecognitionPipeline(keepActiveFlag: true)
            updateHealth(.interrupted("\(failure.text)，可以点「重试」。"))
        }
    }

    func rotateOrRecoverRecognition() {
        guard isActive, !isPausedForPlayback, let url = currentURL else { return }
        // 轮换时保留已经归档的历史，只清理当前旧任务缓冲，并从最新播放点无缝继续
        teardownActiveRecognitionPipeline(keepActiveFlag: true)
        pendingRawText = ""
        activeSentenceAnchorTime = playbackTimeProvider?()
        beginRecognitionPipeline(url: url, isLive: currentIsLive)
    }

    private func scheduleRestart(delay: TimeInterval, generation gen: UUID, action: @escaping () -> Void) {
        restartWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive, !self.isPausedForPlayback, self.sessionGeneration == gen else {
                    return
                }
                action()
            }
        }
        restartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func teardownActiveRecognitionPipeline(keepActiveFlag: Bool) {
        sessionGeneration = UUID()
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        restartWorkItem?.cancel()
        restartWorkItem = nil
        throttleWorkItem?.cancel()
        throttleWorkItem = nil
        pauseCommitWorkItem?.cancel()
        pauseCommitWorkItem = nil

        podcastDownloadObserver = nil
        podcastFeeder?.stop()
        podcastFeeder = nil

        streamTask?.cancel()
        streamTask = nil
        streamSession?.invalidateAndCancel()
        streamSession = nil
        hlsStream?.stop()
        hlsStream = nil
        streamDecoder?.close()
        streamDecoder = nil

        if !keepActiveFlag {
            liveDisplayTimer?.invalidate()
            liveDisplayTimer = nil
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }
}
