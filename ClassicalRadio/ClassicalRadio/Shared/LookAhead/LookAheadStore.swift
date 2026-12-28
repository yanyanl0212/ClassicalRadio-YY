import Foundation

/// Keeps recognised lines on disk, one file for each episode and language.
/// Files used longest ago are deleted first once the directory is over its limit.
struct LookAheadStore {
    /// An hour of speech takes about 100 KB.
    static let shared = LookAheadStore(
        directory: URL.cachesDirectory.appendingPathComponent("ClassicalRadioLookAheadCaptions", isDirectory: true),
        limitBytes: 20_000_000
    )

    let directory: URL
    let limitBytes: Int

    /// Raised when stored lines would come out differently now, so that files written before are dropped.
    private static let version = 1

    private struct StoredTranscript: Codable {
        struct Cue: Codable {
            let start: Double
            let end: Double
            let text: String
        }

        let version: Int
        let audioBytes: Int
        let covered: [[Double]]
        let cues: [Cue]
    }

    /// Empty when nothing is stored, the file cannot be read or is of another version, or the audio is not the file
    /// the lines were made from.
    /// - Parameter audioBytes: The size of the audio file. A feed can serve different audio under the same address.
    func load(audioURL: URL, language: SpeechLanguage, audioBytes: Int) -> LookAheadTranscript {
        let file = fileURL(for: audioURL, language: language)
        guard let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode(StoredTranscript.self, from: data),
              stored.version == Self.version, stored.audioBytes == audioBytes else { return LookAheadTranscript() }
        markUsed(file)
        return LookAheadTranscript(
            cues: stored.cues.map { TranscriptCue(startTime: $0.start, endTime: $0.end, text: $0.text) },
            covered: CoveredRanges(stored.covered.compactMap { $0.count == 2 && $0[0] < $0[1] ? $0[0]..<$0[1] : nil })
        )
    }

    func save(_ transcript: LookAheadTranscript, audioURL: URL, language: SpeechLanguage, audioBytes: Int) {
        let stored = StoredTranscript(
            version: Self.version,
            audioBytes: audioBytes,
            covered: transcript.covered.ranges.map { [$0.lowerBound, $0.upperBound] },
            cues: transcript.cues.map { .init(start: $0.startTime, end: $0.endTime, text: $0.text) }
        )
        let file = fileURL(for: audioURL, language: language)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(stored).write(to: file, options: .atomic)
        } catch {
            return
        }
        deleteOldFiles(keeping: file)
    }

    private func markUsed(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
    }

    private func deleteOldFiles(keeping newFile: URL) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        let newestFirst = files
            .filter { $0.lastPathComponent != newFile.lastPathComponent }
            .compactMap { file -> (file: URL, size: Int, usedAt: Date)? in
                guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
                return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.usedAt > $1.usedAt }

        var total = (try? newFile.resourceValues(forKeys: keys).fileSize) ?? 0
        for entry in newestFirst {
            total += entry.size
            if total > limitBytes {
                try? FileManager.default.removeItem(at: entry.file)
            }
        }
    }

    private func fileURL(for audioURL: URL, language: SpeechLanguage) -> URL {
        let name = PodcastAudioCache.stableFilenameHash(audioURL.absoluteString)
        return directory.appendingPathComponent("\(name).\(language.rawValue).json")
    }
}
