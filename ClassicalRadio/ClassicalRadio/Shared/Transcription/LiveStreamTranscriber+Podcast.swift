import Foundation
import Speech
import Combine

extension LiveStreamTranscriber {
    func prepareCachedPodcastAndStart(url: URL) {
        if let localURL = url.isFileURL ? url : PodcastAudioCache.shared.localFile(for: url) {
            startPodcastRecognition(localURL: localURL, remoteURL: url)
            return
        }

        updateHealth(.preparing("正在缓冲播客音频以同步时间轴…"))
        onPodcastAudioNeeded?()

        // The download belongs to the store, so pausing or seeking only stops the waiting.
        let downloads = PodcastDownloadStore.shared
        podcastDownloadObserver = downloads.$progress
            .map { $0[url] }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] progress in
                guard let self else { return }
                if let progress {
                    self.updateHealth(.preparing("正在缓冲同步音频 (\(Int((progress * 100).rounded()))%)…"))
                    return
                }
                self.podcastDownloadObserver = nil
                if let localURL = PodcastAudioCache.shared.localFile(for: url) {
                    self.startPodcastRecognition(localURL: localURL, remoteURL: url)
                } else {
                    self.updateHealth(.interrupted(downloads.errorMessage == nil ? "下载已取消" : "这一集没下载下来，字幕出不来"))
                    downloads.errorMessage = nil
                }
            }
    }

    /// Recognises ahead of playback when the language allows it on this device, otherwise in step with playback.
    private func startPodcastRecognition(localURL: URL, remoteURL: URL) {
        // A recording is a raw stream, where positions in the file are only estimates.
        guard !remoteURL.isFileURL, !podcastUsesRealTime else {
            startSpeechTaskWithPodcastFile(localURL: localURL, remoteURL: remoteURL)
            return
        }
        updateHealth(.preparing("正在准备字幕…"))
        let language = selectedLanguage
        let gen = sessionGeneration
        Task {
            let session = await LookAheadSession.make(file: localURL, audioURL: remoteURL, language: language)
            guard isActive, sessionGeneration == gen else { return }
            if let session {
                startLookAhead(session)
            } else {
                podcastUsesRealTime = true
                startSpeechTaskWithPodcastFile(localURL: localURL, remoteURL: remoteURL)
            }
        }
    }

    private func startSpeechTaskWithPodcastFile(localURL: URL, remoteURL: URL) {
        guard let (request, gen) = createRecognitionTask(restartHandler: { [weak self] in
            self?.rotateOrRecoverRecognition()
        }) else { return }

        let currentTime = playbackTimeProvider?() ?? 0
        // 提前约 0.7 秒读取音频送给 Speech，抵消识别计算延迟，让字幕正好跟耳朵听到的同步
        let leadSeconds = 0.7

        let feeder = SyncedPodcastAudioFeeder(
            fileURL: localURL,
            initialTime: currentTime + leadSeconds,
            leadSeconds: leadSeconds,
            currentTimeProvider: { [weak self] in
                await MainActor.run {
                    self?.playbackTimeProvider?() ?? 0
                }
            },
            isPlayingProvider: { [weak self] in
                await MainActor.run {
                    self?.playbackPlayingProvider?() ?? false
                }
            },
            onPCMBuffer: { [weak self, weak request] buffer in
                request?.append(buffer)
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.lastAudioFeedAt = Date()
                }
            },
            onReachedEnd: { [weak self] in
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.commitCurrentSentenceIfNeeded()
                    self.recognitionRequest?.endAudio()
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    print("[ClassicalRadio][Captions] \(message)")
                    self.updateHealth(.interrupted("这一集的声音读不出来，字幕出不来"))
                }
            }
        )

        podcastFeeder = feeder
        feeder.start()
        updateHealth(.listening(onDevice: isUsingOnDevice))
        startWatchdog(generation: gen)
    }
}
