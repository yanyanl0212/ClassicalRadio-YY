import Foundation

/// Podcast audio downloaded by the user or for speech recognition. Playback reads the same file, so an episode is not
/// fetched twice.
/// Files used longest ago are deleted first once the cache is over its limit.
struct PodcastAudioCache {
    /// About eight one-hour episodes.
    static let defaultLimitBytes = 500_000_000

    static let shared: PodcastAudioCache = {
        // Older versions kept downloads here and never deleted them.
        let oldDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ClassicalRadioSpeechCache")
        try? FileManager.default.removeItem(at: oldDirectory)
        return PodcastAudioCache(
            directory: URL.cachesDirectory.appendingPathComponent("ClassicalRadioPodcastAudio", isDirectory: true),
            limitBytes: defaultLimitBytes
        )
    }()

    let directory: URL
    let limitBytes: Int

    /// The downloaded file for an episode, or nil. Counts as a use of the file.
    func localFile(for remoteURL: URL) -> URL? {
        let file = fileURL(for: remoteURL)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        markUsed(file)
        return file
    }

    /// Moves a finished download into the cache, then makes room if needed.
    func store(_ downloadedFile: URL, for remoteURL: URL) throws -> URL {
        let file = fileURL(for: remoteURL)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: downloadedFile, to: file)
        markUsed(file)
        deleteOldFiles(keeping: file)
        return file
    }

    /// Unlike `localFile(for:)`, does not count as a use of the file.
    func contains(_ remoteURL: URL) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: remoteURL).path)
    }

    func size(of remoteURL: URL) -> Int {
        (try? fileURL(for: remoteURL).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    func totalBytes() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func delete(_ remoteURL: URL) {
        try? FileManager.default.removeItem(at: fileURL(for: remoteURL))
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func markUsed(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
    }

    /// The new file always stays, even if it is over the limit alone, because it is about to be read.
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

    private func fileURL(for remoteURL: URL) -> URL {
        let fileExtension = remoteURL.pathExtension.isEmpty ? "mp3" : remoteURL.pathExtension
        return directory.appendingPathComponent("\(Self.stableFilenameHash(remoteURL.absoluteString)).\(fileExtension)")
    }

    private static func stableFilenameHash(_ string: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}
