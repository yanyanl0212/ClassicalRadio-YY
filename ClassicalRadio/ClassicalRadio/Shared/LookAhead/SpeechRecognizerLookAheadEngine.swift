import AVFoundation
import Foundation
import Speech

/// Look-ahead with `SFSpeechRecognizer`, for systems without `SpeechAnalyzer` or without its model for the language.
/// A request may not run longer than a minute, so the audio goes in chunks that are cut where it is quiet.
struct SpeechRecognizerLookAheadEngine: LookAheadEngine {
    let locale: Locale

    private static let sampleRate = LookAheadAudioReader.speechFormat.sampleRate
    private static let longestChunkSeconds = 55.0
    private static let shortestChunkSeconds = 35.0
    private static let requestTimeoutSeconds = 60.0
    /// A request that is turned away, and not one that listened and heard nothing, answers sooner than this.
    private static let turnedAwaySeconds = 1.0

    struct RequestTimedOut: Error {}
    struct RecognizerBusy: Error {}
    struct RecognizerUnavailable: Error {}

    static func make(locale: Locale) -> SpeechRecognizerLookAheadEngine? {
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { return nil }
        return SpeechRecognizerLookAheadEngine(locale: locale)
    }

    func recognize(
        file: URL,
        range: Range<Double>,
        onPiece: @escaping @Sendable (LookAheadPiece) async -> Void
    ) async throws {
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { throw RecognizerUnavailable() }
        let format = LookAheadAudioReader.speechFormat
        let reader = try LookAheadAudioReader(file: file, format: format)

        var cursor = range.lowerBound
        while cursor < range.upperBound {
            try Task.checkCancellation()
            let remaining = range.upperBound - cursor
            reader.seek(to: cursor)
            var samples = try reader.readSamples(seconds: min(remaining, Self.longestChunkSeconds))

            // The file can end before the range does.
            let isLast = remaining <= Self.longestChunkSeconds
                || Double(samples.count) < Self.shortestChunkSeconds * Self.sampleRate
            if !isLast {
                let cut = QuietCut.offset(
                    in: samples,
                    searchRange: Int(Self.shortestChunkSeconds * Self.sampleRate)..<samples.count,
                    window: QuietCut.speechWindow
                )
                samples.removeSubrange(cut...)
            }
            let end = isLast ? range.upperBound : cursor + Double(samples.count) / Self.sampleRate

            // Less than a second is what can be left at the end of an episode. It is not worth a request.
            let words = Double(samples.count) < Self.sampleRate
                ? []
                : try await words(in: samples, format: format, recognizer: recognizer)
            let chunkStart = cursor
            await onPiece(LookAheadPiece(
                range: chunkStart..<end,
                words: words.map { TimedWord(text: $0.text, start: chunkStart + $0.start, end: chunkStart + $0.end) }
            ))
            cursor = end
        }
    }

    /// Word times count from the start of `samples`.
    private func words(in samples: [Float], format: AVAudioFormat, recognizer: SFSpeechRecognizer) async throws -> [TimedWord] {
        // A request that starts while an earlier one is still being cancelled is turned away with the same error
        // as audio without speech, only at once.
        for attempt in 1...2 {
            let began = Date()
            let answer = try await request(samples, format: format, recognizer: recognizer)
            let wasTurnedAway = answer.words.isEmpty && answer.foundNoSpeech
                && Date().timeIntervalSince(began) < Self.turnedAwaySeconds
            guard wasTurnedAway else { return answer.words }
            if attempt == 1 {
                try await Task.sleep(for: .seconds(0.5))
            }
        }
        throw RecognizerBusy()
    }

    private func request(
        _ samples: [Float],
        format: AVAudioFormat,
        recognizer: SFSpeechRecognizer
    ) async throws -> (words: [TimedWord], foundNoSpeech: Bool) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { throw RecognizerUnavailable() }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        // Without partial results the last result is all there is, and it holds only the last utterance.
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation

        let state = RequestState()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard state.begin(continuation) else { return }
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.speechRecognitionMetadata != nil || result.isFinal {
                        state.add(result.bestTranscription.segments.map {
                            .init(text: $0.substring, start: $0.timestamp, duration: $0.duration)
                        })
                    }
                    if let error = error as NSError? {
                        switch error.code {
                        case 216, 301: state.finish(throwing: CancellationError())
                        case 1110: state.finish(foundNoSpeech: true)
                        default: state.finish(throwing: error)
                        }
                    } else if result?.isFinal == true {
                        state.finish(foundNoSpeech: false)
                    }
                }
                state.setTask(task)
                request.append(buffer)
                request.endAudio()
                DispatchQueue.global().asyncAfter(deadline: .now() + Self.requestTimeoutSeconds) {
                    state.cancel(throwing: RequestTimedOut())
                }
            }
        } onCancel: {
            state.cancel(throwing: CancellationError())
        }
    }
}

/// What the callbacks of one request share. They come on threads of the recogniser's choosing.
private final class RequestState: @unchecked Sendable {
    typealias Outcome = (words: [TimedWord], foundNoSpeech: Bool)

    private var continuation: CheckedContinuation<Outcome, Error>?
    private let lock = NSLock()
    private var collector = SpeechUtteranceCollector()
    private var task: SFSpeechRecognitionTask?
    private var isCancelled = false

    /// False when the request was cancelled before it began. The continuation is resumed then.
    func begin(_ continuation: CheckedContinuation<Outcome, Error>) -> Bool {
        let isCancelled = lock.withLock { () -> Bool in
            self.continuation = continuation
            return self.isCancelled
        }
        if isCancelled {
            finish(throwing: CancellationError())
        }
        return !isCancelled
    }

    func add(_ segments: [SpeechUtteranceCollector.Segment]) {
        lock.withLock { collector.add(segments) }
    }

    func setTask(_ task: SFSpeechRecognitionTask) {
        let cancelNow = lock.withLock { () -> Bool in
            self.task = task
            return isCancelled
        }
        if cancelNow {
            task.cancel()
        }
    }

    /// Does not wait for the recogniser to confirm, which it does not always do.
    func cancel(throwing error: Error) {
        let task = lock.withLock { () -> SFSpeechRecognitionTask? in
            isCancelled = true
            return self.task
        }
        task?.cancel()
        finish(throwing: error)
    }

    func finish(foundNoSpeech: Bool) {
        let words = lock.withLock { collector.words }
        resume(with: .success((words, foundNoSpeech)))
    }

    func finish(throwing error: Error) {
        resume(with: .failure(error))
    }

    private func resume(with result: Result<Outcome, Error>) {
        let continuation = lock.withLock { () -> CheckedContinuation<Outcome, Error>? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
    }
}
