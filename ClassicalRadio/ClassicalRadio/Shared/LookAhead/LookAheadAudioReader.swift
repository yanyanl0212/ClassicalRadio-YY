import AVFoundation
import Foundation

/// Reads an audio file from any position, converted to the format a recogniser wants.
final class LookAheadAudioReader {
    private let file: AVAudioFile
    private let format: AVAudioFormat
    private let converter: AVAudioConverter

    struct UnreadableAudio: Error {}

    /// What `SFSpeechRecognizer` takes, and what loudness is measured on.
    static let speechFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false
    )!

    /// The length of the file in seconds. Nil when it cannot be opened.
    static func duration(of url: URL) async -> Double? {
        await Task.detached {
            guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 else { return nil }
            return Double(file.length) / file.processingFormat.sampleRate
        }.value
    }

    init(file url: URL, format: AVAudioFormat) throws {
        file = try AVAudioFile(forReading: url)
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format) else { throw UnreadableAudio() }
        self.format = format
        self.converter = converter
    }

    func seek(to seconds: Double) {
        let frame = AVAudioFramePosition(max(0, seconds) * file.processingFormat.sampleRate)
        file.framePosition = min(frame, file.length)
        converter.reset()
    }

    /// The quietest moment in `range` of the file, where recognition can stop without splitting a word.
    /// The end of the range when the file cannot be read.
    static func quietTime(in range: Range<Double>, of url: URL) async -> Double {
        await Task.detached {
            guard let reader = try? LookAheadAudioReader(file: url, format: speechFormat) else { return range.upperBound }
            reader.seek(to: range.lowerBound)
            guard let samples = try? reader.readSamples(seconds: range.upperBound - range.lowerBound),
                  !samples.isEmpty else { return range.upperBound }
            let offset = QuietCut.offset(in: samples, searchRange: 0..<samples.count, window: QuietCut.speechWindow)
            return range.lowerBound + Double(offset) / speechFormat.sampleRate
        }.value
    }

    /// `read(seconds:)` as plain samples. Only for a reader made with `speechFormat`.
    func readSamples(seconds: Double) throws -> [Float] {
        let buffer = try read(seconds: seconds)
        guard let channel = buffer.floatChannelData?[0] else { throw UnreadableAudio() }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    /// The next stretch of audio. Shorter than asked for, or empty, at the end of the file.
    /// Reads that follow one another give audio without a gap. The converter holds the last few hundredths of a
    /// second back for the next read, so a read is that much shorter than asked for.
    func read(seconds: Double) throws -> AVAudioPCMBuffer {
        let source = file.processingFormat
        var framesLeft = AVAudioFrameCount(
            min((seconds * source.sampleRate).rounded(), Double(file.length - file.framePosition))
        )
        let capacity = AVAudioFrameCount(Double(framesLeft) * format.sampleRate / source.sampleRate) + 4096
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw UnreadableAudio() }

        var readError: Error?
        var convertError: NSError?
        let status = converter.convert(to: output, error: &convertError) { [file] _, inputStatus in
            let count = min(framesLeft, 32_768)
            guard count > 0, let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: count) else {
                // Not the end of the stream: the next read carries on from here.
                inputStatus.pointee = .noDataNow
                return nil
            }
            do {
                try file.read(into: input, frameCount: count)
            } catch {
                readError = error
            }
            guard readError == nil, input.frameLength > 0 else {
                framesLeft = 0
                inputStatus.pointee = .noDataNow
                return nil
            }
            framesLeft -= input.frameLength
            inputStatus.pointee = .haveData
            return input
        }
        if let readError {
            throw readError
        }
        if status == .error {
            throw convertError ?? UnreadableAudio()
        }
        return output
    }
}
