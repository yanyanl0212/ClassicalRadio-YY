import AVFoundation
import Combine
import Foundation

/// A saved piece of a radio station. The audio is next to the others in `RadioRecorder`'s directory.
struct Recording: Identifiable, Codable, Equatable {
    let id: UUID
    let stationID: UUID
    let stationName: String
    let startedAt: Date
    let fileName: String
    /// Nil until the recording ends.
    var duration: Double?

    var title: String {
        "\(stationName) \(startedAt.formatted(.dateTime.month().day().hour().minute()))"
    }
}

/// Saves the station's own stream to a file, without decoding it. Recordings are never deleted automatically.
@MainActor
final class RadioRecorder: ObservableObject {
    /// Stops a recording the user forgot. Three hours take about 170 MB at 128 kbps.
    nonisolated static let defaultMaxDuration: TimeInterval = 3 * 60 * 60

    static let shared = RadioRecorder(
        directory: URL.applicationSupportDirectory.appendingPathComponent("Recordings", isDirectory: true)
    )

    @Published private(set) var recordings: [Recording] = []
    /// When the current recording started. Nil when nothing is being recorded.
    @Published private(set) var startedAt: Date?
    @Published var errorMessage: String?

    private let directory: URL
    private let configuration: URLSessionConfiguration
    private let maxDuration: TimeInterval
    private let storageKey = "classical_radio_recordings_v1"
    private let defaults: UserDefaults
    private var stream: RecordingStream?
    private var timeLimit: Task<Void, Never>?

    init(
        directory: URL,
        configuration: URLSessionConfiguration = .ephemeral,
        maxDuration: TimeInterval = defaultMaxDuration,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self.directory = directory
        self.configuration = configuration
        self.maxDuration = maxDuration
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([Recording].self, from: data) {
            recordings = decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        }
        // The app was closed while recording. The audio up to that point is still good.
        for recording in recordings where recording.duration == nil {
            measureDuration(of: recording)
        }
    }

    func fileURL(for recording: Recording) -> URL {
        directory.appendingPathComponent(recording.fileName)
    }

    func sizeText(for recording: Recording) -> String {
        PodcastDownloadStore.sizeText(size(of: recording))
    }

    var totalBytes: Int {
        recordings.reduce(0) { $0 + size(of: $1) }
    }

    func start(stationID: UUID, stationName: String, url: URL) {
        guard stream == nil else { return }
        let id = UUID()
        let date = Date()
        startedAt = date

        let stream = RecordingStream(
            url: url,
            configuration: configuration,
            file: { [directory] fileExtension in
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                return directory.appendingPathComponent("\(id.uuidString).\(fileExtension)")
            },
            onFirstAudio: { [weak self] file in
                Task { @MainActor in
                    // Saved right away, so a crash does not lose the recording.
                    self?.recordings.insert(
                        Recording(
                            id: id,
                            stationID: stationID,
                            stationName: stationName,
                            startedAt: date,
                            fileName: file.lastPathComponent
                        ),
                        at: 0
                    )
                    self?.save()
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.startedAt == date else { return }
                    self.stop()
                    print("[ClassicalRadio][Recorder] \(message)")
                    self.errorMessage = "录音停了，已经录下的部分保留着。"
                }
            }
        )
        self.stream = stream
        stream.start()
        timeLimit = Task { [weak self, maxDuration] in
            try? await Task.sleep(for: .seconds(maxDuration))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    /// Starts to record the station, or ends the recording that runs.
    func toggle(station: PlaybackItem) {
        if startedAt != nil {
            stop()
        } else {
            start(stationID: station.subscriptionID, stationName: station.title, url: station.url)
        }
    }

    /// A recording starts only while the station plays, and can always be ended.
    func canToggle(isPlaying: Bool) -> Bool {
        startedAt != nil || isPlaying
    }

    func stop() {
        guard let stream else { return }
        stream.stop { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                for recording in self.recordings where recording.duration == nil && recording.startedAt != self.startedAt {
                    self.measureDuration(of: recording)
                }
            }
        }
        self.stream = nil
        startedAt = nil
        timeLimit?.cancel()
        timeLimit = nil
    }

    func delete(_ recording: Recording) {
        try? FileManager.default.removeItem(at: fileURL(for: recording))
        recordings.removeAll { $0.id == recording.id }
        save()
    }

    private func measureDuration(of recording: Recording) {
        let asset = AVURLAsset(
            url: fileURL(for: recording),
            options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        )
        Task {
            let seconds = (try? await asset.load(.duration).seconds) ?? 0
            guard let index = recordings.firstIndex(where: { $0.id == recording.id }) else { return }
            recordings[index].duration = seconds.isFinite ? seconds : 0
            save()
        }
    }

    private func size(of recording: Recording) -> Int {
        (try? fileURL(for: recording).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(recordings) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

/// Reads one station and appends its MP3 or AAC audio to a file.
private final class RecordingStream: NSObject, URLSessionDataDelegate {
    private let url: URL
    private let configuration: URLSessionConfiguration
    private let makeFile: (String) throws -> URL
    private let onFirstAudio: (URL) -> Void
    private let onError: (String) -> Void
    /// Everything below is used on this queue only.
    private let queue = OperationQueue()
    private var session: URLSession?
    private var hlsStream: HLSAudioStream?
    private var fileExtension = "mp3"
    private var output: FileHandle?
    private var isStopped = false

    init(
        url: URL,
        configuration: URLSessionConfiguration,
        file: @escaping (String) throws -> URL,
        onFirstAudio: @escaping (URL) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.url = url
        self.configuration = configuration
        makeFile = file
        self.onFirstAudio = onFirstAudio
        self.onError = onError
        queue.maxConcurrentOperationCount = 1
    }

    func start() {
        queue.addOperation { [self] in
            if url.pathExtension.lowercased() == "m3u8" {
                startHLS()
                return
            }
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            self.session = session
            var request = URLRequest(url: url)
            request.setValue("ClassicalRadio/1.0", forHTTPHeaderField: "User-Agent")
            // Song titles inside the audio would be heard as clicks.
            request.setValue("0", forHTTPHeaderField: "Icy-MetaData")
            session.dataTask(with: request).resume()
        }
    }

    func stop(onClosed: @escaping () -> Void) {
        queue.addOperation { [self] in
            close()
            onClosed()
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let http = response as? HTTPURLResponse
        let contentType = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if let http, !(200...299).contains(http.statusCode) {
            completionHandler(.cancel)
            fail("电台服务器返回 \(http.statusCode)")
        } else if contentType.contains("mpegurl") {
            completionHandler(.cancel)
            startHLS()
        } else if contentType.contains("text/") {
            completionHandler(.cancel)
            fail("该地址返回的不是音频流")
        } else {
            fileExtension = contentType.contains("aac") ? "aac" : "mp3"
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard hlsStream == nil, (error as? URLError)?.code != .cancelled else { return }
        fail(error?.localizedDescription ?? "电台断开了连接")
    }

    private func startHLS() {
        guard !isStopped else { return }
        fileExtension = "aac"
        let stream = HLSAudioStream(
            url: url,
            leadSeconds: 0,
            onData: { [weak self] data, _ in
                self?.queue.addOperation { self?.append(data) }
            },
            onError: { [weak self] error in
                self?.queue.addOperation { self?.fail(error.localizedDescription) }
            }
        )
        hlsStream = stream
        stream.start()
    }

    private func append(_ data: Data) {
        guard !isStopped else { return }
        do {
            if output == nil {
                let file = try makeFile(fileExtension)
                try Data().write(to: file)
                output = try FileHandle(forWritingTo: file)
                onFirstAudio(file)
            }
            try output?.write(contentsOf: data)
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        guard !isStopped else { return }
        close()
        onError(message)
    }

    private func close() {
        isStopped = true
        session?.invalidateAndCancel()
        session = nil
        hlsStream?.stop()
        try? output?.close()
        output = nil
    }
}
