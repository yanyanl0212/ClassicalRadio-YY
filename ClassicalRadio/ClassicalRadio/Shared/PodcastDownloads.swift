import Combine
import Foundation

/// A podcast episode whose audio is on the device.
struct DownloadedEpisode: Identifiable, Codable, Equatable {
    let subscriptionID: UUID
    let podcastName: String
    let episode: Episode

    var id: URL { episode.audioURL }
}

/// Lists the episodes in `PodcastAudioCache` and downloads new ones.
/// The files decide what is listed, because the cache and iOS can both delete them.
@MainActor
final class PodcastDownloadStore: ObservableObject {
    static let shared = PodcastDownloadStore(cache: .shared)

    @Published private(set) var episodes: [DownloadedEpisode] = []
    @Published private(set) var totalBytes = 0
    /// Downloads in progress, oldest first.
    @Published private(set) var downloading: [DownloadedEpisode] = []
    /// From 0 to 1, by audio URL. Holds only the downloads in progress.
    @Published private(set) var progress: [URL: Double] = [:]
    @Published var errorMessage: String?

    private let cache: PodcastAudioCache
    private let configuration: URLSessionConfiguration
    private let storageKey = "classical_radio_downloaded_episodes_v1"
    private let defaults: UserDefaults
    private var sessions: [URL: URLSession] = [:]

    init(
        cache: PodcastAudioCache,
        configuration: URLSessionConfiguration = .ephemeral,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self.cache = cache
        self.configuration = configuration
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([DownloadedEpisode].self, from: data) {
            episodes = decoded
        }
        refresh()
    }

    var limitBytes: Int { cache.limitBytes }

    func isDownloaded(_ episode: Episode) -> Bool {
        episodes.contains { $0.id == episode.audioURL }
    }

    func sizeText(for entry: DownloadedEpisode) -> String {
        Self.sizeText(cache.size(of: entry.id))
    }

    /// Does nothing if the audio is already here or on its way.
    func download(_ entry: DownloadedEpisode) {
        let url = entry.id
        guard sessions[url] == nil, !cache.contains(url) else { return }
        progress[url] = 0
        downloading.append(entry)

        let delegate = PodcastDownloadDelegate(
            onProgress: { [weak self] fraction in
                Task { @MainActor in
                    // One update per percent is enough for the ring.
                    guard let self, let shown = self.progress[url], fraction - shown >= 0.01 else { return }
                    self.progress[url] = fraction
                }
            },
            onFinished: { [weak self, cache] file in
                let result = Result { try cache.store(file, for: url) }
                Task { @MainActor in
                    guard let self, self.sessions[url] != nil else { return }
                    self.finish(url)
                    switch result {
                    case .success: self.add(entry)
                    case .failure(let error): self.errorMessage = "下载失败：\(error.localizedDescription)"
                    }
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.sessions[url] != nil else { return }
                    self.finish(url)
                    self.errorMessage = "下载失败：\(message)"
                }
            }
        )
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        sessions[url] = session
        var request = URLRequest(url: url)
        request.setValue("ClassicalRadio/1.0 (iOS; macOS)", forHTTPHeaderField: "User-Agent")
        session.downloadTask(with: request).resume()
    }

    func cancelDownload(of episode: Episode) {
        sessions[episode.audioURL]?.invalidateAndCancel()
        finish(episode.audioURL)
    }

    /// Lists an episode whose file is already in the cache.
    func add(_ entry: DownloadedEpisode) {
        episodes.removeAll { $0.id == entry.id }
        episodes.insert(entry, at: 0)
        refresh()
    }

    func delete(_ entry: DownloadedEpisode) {
        cache.delete(entry.id)
        refresh()
    }

    func deleteAll() {
        cache.deleteAll()
        refresh()
    }

    /// Drops the episodes whose file is gone.
    func refresh() {
        episodes.removeAll { !cache.contains($0.id) }
        totalBytes = cache.totalBytes()
        if let data = try? JSONEncoder().encode(episodes) {
            defaults.set(data, forKey: storageKey)
        }
    }

    static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func finish(_ url: URL) {
        sessions.removeValue(forKey: url)?.finishTasksAndInvalidate()
        progress[url] = nil
        downloading.removeAll { $0.id == url }
    }
}

final class PodcastDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Double) -> Void
    private let onFinished: (URL) -> Void
    private let onError: (String) -> Void

    init(
        onProgress: @escaping (Double) -> Void,
        onFinished: @escaping (URL) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.onProgress = onProgress
        self.onFinished = onFinished
        self.onError = onError
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // An error page must not be saved as audio.
        if let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode, !(200...299).contains(statusCode) {
            onError("HTTP \(statusCode)")
            return
        }
        onFinished(location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        onError(error.localizedDescription)
    }
}
