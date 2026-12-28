import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Fetches cover pictures and keeps them in memory and in a folder, so each is downloaded once.
@MainActor
final class CoverImageLoader {
    static let shared = CoverImageLoader(
        folder: URL.cachesDirectory.appendingPathComponent("ClassicalRadioCovers", isDirectory: true)
    )

    /// Enough for the largest cover on screen. A podcast's own file can be 3000 pixels wide.
    nonisolated static let maxPixelSide = 600
    /// A new album cover comes with every track heard, so the folder would grow without end.
    nonisolated static let maxAge: TimeInterval = 30 * 24 * 3600

    private let folder: URL
    private let memory = NSCache<NSURL, CGImage>()
    private var loading: [URL: Task<CGImage?, Never>] = [:]

    init(folder: URL) {
        self.folder = folder
        memory.totalCostLimit = 30 * 1024 * 1024
        Task.detached(priority: .utility) {
            Self.deleteOldFiles(in: folder)
        }
    }

    /// The picture if it is in memory, without a wait.
    func cached(_ url: URL) -> CGImage? {
        memory.object(forKey: url as NSURL)
    }

    /// Nil when the picture cannot be had, such as with no network.
    func image(for url: URL) async -> CGImage? {
        if let image = cached(url) {
            return image
        }
        if let running = loading[url] {
            return await running.value
        }
        let file = folder.appendingPathComponent(Self.fileName(for: url))
        let task = Task.detached(priority: .userInitiated) {
            await Self.load(url, keptAt: file)
        }
        loading[url] = task
        let image = await task.value
        loading[url] = nil
        if let image {
            memory.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        }
        return image
    }

    private nonisolated static func load(_ url: URL, keptAt file: URL) async -> CGImage? {
        if let kept = CGImageSourceCreateWithURL(file as CFURL, nil), let image = scaledDown(kept) {
            return image
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) ?? true,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = scaledDown(source) else { return nil }
        save(image, to: file)
        return image
    }

    private nonisolated static func scaledDown(_ source: CGImageSource) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSide
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private nonisolated static func save(_ image: CGImage, to file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(
            file as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        )
        CGImageDestinationFinalize(destination)
    }

    private nonisolated static func fileName(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    nonisolated static func deleteOldFiles(in folder: URL, now: Date = Date()) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        for file in files {
            let saved = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
            if now.timeIntervalSince(saved) > maxAge {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}
