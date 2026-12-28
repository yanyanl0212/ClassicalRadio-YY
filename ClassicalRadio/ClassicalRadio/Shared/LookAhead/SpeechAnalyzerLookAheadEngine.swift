import AVFoundation
import Foundation
import Speech

/// Look-ahead with `SpeechAnalyzer`, which is several times faster than `SFSpeechRecognizer` and adds punctuation.
@available(iOS 26, macOS 26, *)
struct SpeechAnalyzerLookAheadEngine: LookAheadEngine {
    let locale: Locale

    /// One long buffer loses all but its end, so the audio goes in short ones.
    private static let bufferSeconds = 5.0

    struct NoAudioFormat: Error {}

    /// Nil unless the model for the language is on the device already. Never starts a download.
    static func make(locale: Locale) async -> SpeechAnalyzerLookAheadEngine? {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
              await SpeechTranscriber.installedLocales.contains(where: {
                  $0.identifier(.bcp47) == supported.identifier(.bcp47)
              }) else { return nil }

        let transcriber = makeTranscriber(locale: supported)
        if await AssetInventory.status(forModules: [transcriber]) != .installed {
            // An installed model can still need to be claimed by this app. That does not download anything.
            _ = try? await AssetInventory.reserve(locale: supported)
            guard await AssetInventory.status(forModules: [transcriber]) == .installed else { return nil }
        }
        return SpeechAnalyzerLookAheadEngine(locale: supported)
    }

    func recognize(
        file: URL,
        range: Range<Double>,
        onPiece: @escaping @Sendable (LookAheadPiece) async -> Void
    ) async throws {
        let transcriber = Self.makeTranscriber(locale: locale)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw NoAudioFormat()
        }
        let reader = try LookAheadAudioReader(file: file, format: format)
        reader.seek(to: range.lowerBound)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        // Every result is final, so what a cancelled run got through is kept.
        let collected = Task {
            var coveredEnd = range.lowerBound
            for try await result in transcriber.results {
                var words: [TimedWord] = []
                for run in result.text.runs {
                    guard let time = run.audioTimeRange else { continue }
                    let text = String(result.text[run.range].characters).trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty else { continue }
                    words.append(TimedWord(
                        text: text,
                        start: range.lowerBound + time.start.seconds,
                        end: range.lowerBound + time.end.seconds
                    ))
                }
                let end = min(range.upperBound, range.lowerBound + result.range.end.seconds)
                guard end > coveredEnd else { continue }
                await onPiece(LookAheadPiece(range: coveredEnd..<end, words: words))
                coveredEnd = end
            }
            return coveredEnd
        }

        do {
            try await withTaskCancellationHandler {
                try await analyzer.start(inputSequence: inputs)
                var framesSent: Int64 = 0
                var secondsLeft = range.upperBound - range.lowerBound
                while secondsLeft > 0 {
                    try Task.checkCancellation()
                    let buffer = try reader.read(seconds: min(secondsLeft, Self.bufferSeconds))
                    guard buffer.frameLength > 0 else { break }
                    let startTime = CMTime(value: framesSent, timescale: CMTimeScale(format.sampleRate))
                    input.yield(AnalyzerInput(buffer: buffer, bufferStartTime: startTime))
                    framesSent += Int64(buffer.frameLength)
                    secondsLeft -= Self.bufferSeconds
                }
                input.finish()
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } onCancel: {
                Task { await analyzer.cancelAndFinishNow() }
            }
        } catch {
            input.finish()
            await analyzer.cancelAndFinishNow()
            collected.cancel()
            throw error
        }
        let coveredEnd = try await collected.value
        // A cancelled analysis can end without an error, short of the end of the range.
        try Task.checkCancellation()
        if coveredEnd < range.upperBound {
            await onPiece(LookAheadPiece(range: coveredEnd..<range.upperBound, words: []))
        }
    }

    private static func makeTranscriber(locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }
}
