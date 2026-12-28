import Foundation

/// Recognises one episode in one language ahead of playback, a stretch at a time, and keeps the lines on disk.
@MainActor
final class LookAheadSession {
    private(set) var transcript: LookAheadTranscript
    let duration: Double
    /// True while the next stretch is held back because the device is hot.
    private(set) var isWaitingToCool = false
    /// Called when lines were added.
    var onUpdate: (() -> Void)?
    /// Called when recognition keeps failing and captions need another source.
    var onFailure: (() -> Void)?

    private let file: URL
    private let audioURL: URL
    private let language: SpeechLanguage
    private let engine: any LookAheadEngine
    private let store: LookAheadStore
    private let audioBytes: Int

    private var task: Task<Void, Never>?
    private var blockID = 0
    private var running: LookAheadRun?
    private var hasRecognized = false
    private var failureCount = 0
    private var retryNotBefore = Date.distantPast

    private static let retryDelaySeconds = 10.0
    private static let failureLimit = 3

    /// Nil when the language cannot be recognised ahead on this device, or the file cannot be read.
    static func make(file: URL, audioURL: URL, language: SpeechLanguage) async -> LookAheadSession? {
        guard let engine = await LookAheadEngines.engine(for: language),
              let duration = await LookAheadAudioReader.duration(of: file) else { return nil }
        return LookAheadSession(file: file, audioURL: audioURL, duration: duration, language: language, engine: engine)
    }

    /// - Parameters:
    ///   - file: The audio on disk.
    ///   - audioURL: Where the episode comes from, which is what the stored lines are filed under.
    init(
        file: URL,
        audioURL: URL,
        duration: Double,
        language: SpeechLanguage,
        engine: any LookAheadEngine,
        store: LookAheadStore = .shared
    ) {
        self.file = file
        self.audioURL = audioURL
        self.duration = duration
        self.language = language
        self.engine = engine
        self.store = store
        audioBytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        transcript = store.load(audioURL: audioURL, language: language, audioBytes: audioBytes)
    }

    /// Starts recognising the next stretch if playback at `position` needs one.
    func schedule(at position: Double) {
        isWaitingToCool = false
        guard Date() >= retryNotBefore,
              let block = LookAheadPlanner.nextBlock(
                  position: position,
                  duration: duration,
                  covered: transcript.covered,
                  running: running
              ) else { return }
        // Recognition is a burst of heavy work, which a hot device should not start.
        isWaitingToCool = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        if !isWaitingToCool {
            start(block)
        }
    }

    /// Stops recognising. What is on disk stays.
    func cancel() {
        task?.cancel()
        task = nil
        onUpdate = nil
        onFailure = nil
    }

    private func start(_ block: LookAheadBlock) {
        let previous = task
        previous?.cancel()
        blockID += 1
        let id = blockID
        running = LookAheadRun(range: block.range, cursor: block.range.lowerBound)
        let onPiece: @Sendable (LookAheadPiece) async -> Void = { [weak self] piece in
            await self?.merge(piece, blockID: id)
        }
        task = Task { [weak self, engine, file] in
            // Only one recognition can run on a device at a time.
            await previous?.value
            var failed = false
            do {
                try Task.checkCancellation()
                var end = block.range.upperBound
                if let search = block.quietEndSearch {
                    end = await LookAheadAudioReader.quietTime(in: search, of: file)
                }
                try await engine.recognize(file: file, range: block.range.lowerBound..<end, onPiece: onPiece)
            } catch {
                failed = !Task.isCancelled
            }
            self?.finished(blockID: id, failed: failed)
        }
    }

    /// A piece of a cancelled recognition is still good, so it is kept too.
    private func merge(_ piece: LookAheadPiece, blockID id: Int) {
        transcript.merge(LookAheadCueBuilder.cues(from: piece.words), covering: piece.range)
        store.save(transcript, audioURL: audioURL, language: language, audioBytes: audioBytes)
        if id == blockID {
            running?.cursor = piece.range.upperBound
            hasRecognized = true
            failureCount = 0
        }
        onUpdate?()
    }

    /// A stretch that failed is not marked as covered, so it is recognised again later.
    private func finished(blockID id: Int, failed: Bool) {
        guard id == blockID else { return }
        running = nil
        guard failed else { return }
        failureCount += 1
        if !hasRecognized || failureCount >= Self.failureLimit {
            onFailure?()
        } else {
            retryNotBefore = Date().addingTimeInterval(Self.retryDelaySeconds)
        }
    }
}
