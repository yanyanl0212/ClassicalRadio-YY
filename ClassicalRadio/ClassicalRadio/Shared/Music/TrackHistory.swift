import Combine
import Foundation

/// The tracks each station played while the user listened. They stay until the user clears them.
@MainActor
final class TrackHistoryStore: ObservableObject {
    /// For each station. The oldest track goes first.
    nonisolated static let maxEntriesPerStation = 100

    static let shared = TrackHistoryStore(
        fileURL: URL.applicationSupportDirectory.appendingPathComponent("TrackHistory.json")
    )

    /// Newest first, all stations together.
    @Published private(set) var entries: [TrackHistoryEntry] = []

    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([TrackHistoryEntry].self, from: data) {
            // Labels stored before the app knew them.
            entries = decoded.filter { !TrackTitleParts.isPlayoutLabel($0.title) }
        }
    }

    func entries(for stationID: UUID) -> [TrackHistoryEntry] {
        entries.filter { $0.stationID == stationID }
    }

    func add(title: String, stationID: UUID, stationName: String, at timestamp: Date = Date()) {
        // A station sends the current title again when the user comes back to it.
        if let last = entries.first(where: { $0.stationID == stationID }),
           last.title.caseInsensitiveCompare(title) == .orderedSame {
            return
        }
        entries.insert(
            TrackHistoryEntry(title: title, stationID: stationID, stationName: stationName, timestamp: timestamp),
            at: 0
        )
        let ofStation = entries.indices.filter { entries[$0].stationID == stationID }
        if ofStation.count > Self.maxEntriesPerStation, let oldest = ofStation.last {
            entries.remove(at: oldest)
        }
        save()
    }

    /// Notes the album found for a track, which is known only some time after the track began.
    func setArtwork(_ url: URL, title: String, stationID: UUID) {
        guard let index = entries.firstIndex(where: {
            $0.stationID == stationID && $0.title.caseInsensitiveCompare(title) == .orderedSame
        }) else { return }
        entries[index].artworkURL = url
        save()
    }

    func remove(_ entry: TrackHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    /// Forgets the tracks of one station, or of all of them.
    func clear(stationID: UUID? = nil) {
        entries.removeAll { stationID == nil || $0.stationID == stationID }
        save()
    }

    /// Adds the tracks of a backup that are not here yet. Returns how many were added.
    @discardableResult
    func restore(_ backup: [TrackHistoryEntry]) -> Int {
        let known = Set(entries.map(\.id))
        let missing = backup.filter { !known.contains($0.id) && !TrackTitleParts.isPlayoutLabel($0.title) }
        var perStation: [UUID: Int] = [:]
        let merged = (entries + missing)
            .sorted { $0.timestamp > $1.timestamp }
            .filter { entry in
                perStation[entry.stationID, default: 0] += 1
                return perStation[entry.stationID, default: 0] <= Self.maxEntriesPerStation
            }
        let kept = Set(merged.map(\.id))
        entries = merged
        save()
        return missing.filter { kept.contains($0.id) }.count
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
    }
}
