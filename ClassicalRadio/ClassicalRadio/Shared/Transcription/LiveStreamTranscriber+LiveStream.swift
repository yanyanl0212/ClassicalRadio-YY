import Foundation
import Speech
import AudioToolbox

extension LiveStreamTranscriber {
    func startSpeechTaskWithLiveStream(url: URL) {
        guard let (request, gen) = createRecognitionTask(restartHandler: { [weak self] in
            self?.rotateOrRecoverRecognition()
        }) else { return }

        updateHealth(.preparing(isUsingOnDevice ? "正在连接（设备端识别）…" : "正在连接电台音频流…"))

        let isHLS = isHLSStream(url)
        let hint = isHLS ? kAudioFileAAC_ADTSType : Self.fileTypeHint(for: url)
        var didReceiveAudio = false

        let audioDecoder = StreamAudioDecoder(
            fileTypeHint: hint,
            dropsConnectBurst: !isHLS,
            onPCMBuffer: { [weak self, weak request] pcmBuffer in
                request?.append(pcmBuffer)
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.lastAudioFeedAt = Date()
                }
            },
            onStatus: { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    if !didReceiveAudio {
                        didReceiveAudio = true
                        self.updateHealth(.listening(onDevice: self.isUsingOnDevice))
                    }
                }
            }
        )
        streamDecoder = audioDecoder

        if isHLS {
            startHLSStream(url: url, decoder: audioDecoder, generation: gen)
            startLiveDisplayQueueTimer()
            startWatchdog(generation: gen)
            return
        }

        let sessionDelegate = AudioStreamSessionDelegate(
            onResponse: { [weak self, weak audioDecoder] response in
                if let http = response as? HTTPURLResponse {
                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if contentType.contains("mpegurl") {
                        Task { @MainActor in
                            guard let self, self.isActive, self.sessionGeneration == gen else { return }
                            self.detectedHLSURLs.insert(url)
                            self.rotateOrRecoverRecognition()
                        }
                        return false
                    }
                    if contentType.contains("text/") {
                        Task { @MainActor in
                            guard let self, self.isActive, self.sessionGeneration == gen else { return }
                            self.isActive = false
                            self.teardownActiveRecognitionPipeline(keepActiveFlag: false)
                            self.updateHealth(.interrupted("该地址返回的不是音频流，无法识别字幕。"))
                        }
                        return false
                    }
                    if contentType.contains("aac") {
                        audioDecoder?.updateFileTypeHint(kAudioFileAAC_ADTSType)
                    } else if contentType.contains("mpeg") || contentType.contains("mp3") {
                        audioDecoder?.updateFileTypeHint(kAudioFileMP3Type)
                    }
                }
                return true
            },
            onData: { [weak audioDecoder] data in
                audioDecoder?.appendData(data)
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.handleTaskError(message: message, generation: gen, recoverable: true)
                }
            }
        )

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config, delegate: sessionDelegate, delegateQueue: nil)
        streamSession = session

        var urlRequest = URLRequest(url: url)
        urlRequest.setValue("ClassicalRadio/1.0", forHTTPHeaderField: "User-Agent")
        urlRequest.setValue("0", forHTTPHeaderField: "Icy-MetaData")

        let task = session.dataTask(with: urlRequest)
        streamTask = task
        task.resume()
        startLiveDisplayQueueTimer()
        startWatchdog(generation: gen)
    }

    func isHLSStream(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8" || detectedHLSURLs.contains(url)
    }

    private func startHLSStream(url: URL, decoder: StreamAudioDecoder, generation gen: UUID) {
        let stream = HLSAudioStream(
            url: url,
            leadSeconds: Self.defaultLiveDelaySeconds,
            playerPoint: liveHLSPlayerPointProvider?(),
            resumeAt: hlsPosition,
            onData: { [weak self, weak decoder] data, position in
                decoder?.appendData(data)
                Task { @MainActor in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.hlsPosition = position
                }
            },
            onError: { [weak self] error in
                Task { @MainActor in
                    guard let self, self.isActive, self.sessionGeneration == gen else { return }
                    self.handleTaskError(
                        message: error.localizedDescription,
                        generation: gen,
                        recoverable: error as? HLSError != .unsupportedFormat
                    )
                }
            }
        )
        hlsStream = stream
        stream.start()
    }

    private static func fileTypeHint(for url: URL) -> AudioFileTypeID {
        let ext = url.pathExtension.lowercased()
        if ext == "mp3" { return kAudioFileMP3Type }
        if ext == "aac" { return kAudioFileAAC_ADTSType }
        return 0
    }
}
