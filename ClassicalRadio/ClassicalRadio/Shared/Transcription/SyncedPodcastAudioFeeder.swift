import Foundation
import AVFoundation

// MARK: - 播客精准时间同步音频读取器（严格跟随 AVPlayer.currentTime，不超前暴冲也不从 00:00 重复）

final class SyncedPodcastAudioFeeder {
    private let fileURL: URL
    private let initialTime: Double
    private let leadSeconds: Double
    private let currentTimeProvider: () async -> Double
    private let isPlayingProvider: () async -> Bool
    private let onPCMBuffer: (AVAudioPCMBuffer) -> Void
    private let onReachedEnd: () -> Void
    private let onError: (String) -> Void

    private var feedTask: Task<Void, Never>?

    init(
        fileURL: URL,
        initialTime: Double,
        leadSeconds: Double,
        currentTimeProvider: @escaping () async -> Double,
        isPlayingProvider: @escaping () async -> Bool,
        onPCMBuffer: @escaping (AVAudioPCMBuffer) -> Void,
        onReachedEnd: @escaping () -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.fileURL = fileURL
        self.initialTime = initialTime
        self.leadSeconds = leadSeconds
        self.currentTimeProvider = currentTimeProvider
        self.isPlayingProvider = isPlayingProvider
        self.onPCMBuffer = onPCMBuffer
        self.onReachedEnd = onReachedEnd
        self.onError = onError
    }

    func start() {
        stop()
        feedTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.runLoop()
        }
    }

    func stop() {
        feedTask?.cancel()
        feedTask = nil
    }

    private func runLoop() async {
        let audioFile: AVAudioFile
        do {
            audioFile = try AVAudioFile(forReading: fileURL)
        } catch {
            onError(error.localizedDescription)
            return
        }

        let sourceFormat = audioFile.processingFormat
        let sampleRate = sourceFormat.sampleRate
        guard sampleRate > 0 else {
            onError("音频采样率无效")
            return
        }

        // 转为 16kHz 单声道 Float32 PCM，最适配 SFSpeechRecognizer
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ),
        let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            onError("无法初始化音频格式转换器")
            return
        }

        let startFrame = AVAudioFramePosition(max(0, initialTime) * sampleRate)
        audioFile.framePosition = min(startFrame, audioFile.length)

        let chunkDuration: Double = 0.25
        let framesPerChunk = AVAudioFrameCount(max(1024, Int(sampleRate * chunkDuration)))

        while !Task.isCancelled {
            let playing = await isPlayingProvider()
            if !playing {
                try? await Task.sleep(nanoseconds: 150_000_000)
                continue
            }

            let playerTime = await currentTimeProvider()
            let targetReadTime = playerTime + leadSeconds
            let currentReadTime = Double(audioFile.framePosition) / sampleRate

            // 如果读取进度已经超前播放位置超过 0.35 秒，安静等待音频追上（完美适应 0.8x / 1.0x 倍速）
            if currentReadTime > targetReadTime + 0.35 {
                try? await Task.sleep(nanoseconds: 120_000_000)
                continue
            }

            // 如果读取进度落后播放位置超过 2.5 秒，直接快进对齐到当前播放点
            if targetReadTime - currentReadTime > 2.5 {
                let alignedFrame = AVAudioFramePosition(max(0, targetReadTime) * sampleRate)
                audioFile.framePosition = min(alignedFrame, audioFile.length)
            }

            if audioFile.framePosition >= audioFile.length {
                onReachedEnd()
                return
            }

            guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: framesPerChunk) else {
                return
            }
            do {
                try audioFile.read(into: inputBuffer, frameCount: framesPerChunk)
            } catch {
                onError(error.localizedDescription)
                return
            }

            if inputBuffer.frameLength == 0 {
                onReachedEnd()
                return
            }

            let ratio = targetFormat.sampleRate / sourceFormat.sampleRate
            let outCapacity = AVAudioFrameCount(max(512, Int(Double(inputBuffer.frameLength) * ratio) + 64))
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                continue
            }

            var provided = false
            var convertError: NSError?
            let status = converter.convert(to: outBuffer, error: &convertError) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return inputBuffer
            }

            if status != .error, outBuffer.frameLength > 0 {
                onPCMBuffer(outBuffer)
            }
        }
    }
}
