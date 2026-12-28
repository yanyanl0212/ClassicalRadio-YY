import Foundation

extension AudioPlayerManager {
    /// What was heard last, for when nothing plays.
    var lastListened: ResumeTarget? {
        ResumeTarget.latest(radio: lastPlayedRadio, radioPlayedAt: lastRadioPlayedAt, podcast: lastPlayedPodcastEntry)
    }

    /// The other kind heard before the current one: the episode while a station plays, and the station while an episode plays.
    var switchBackTarget: ResumeTarget? {
        guard let currentItem else { return nil }
        if currentItem.isLive {
            return lastPlayedPodcastEntry.map(ResumeTarget.podcast)
        }
        return lastPlayedRadio.map(ResumeTarget.radio)
    }

    func resume(_ target: ResumeTarget) {
        switch target {
        case .radio(let station):
            playLive(subscription: station)
        case .podcast(let entry):
            playFromHistory(entry)
        }
    }

    var lastPlayedPodcastEntry: PodcastPlayHistoryEntry? {
        podcastPlayHistory.first
    }

    func resumePodcast(from entry: PodcastPlayHistoryEntry) {
        playFromHistory(entry)
    }

    /// Where the user stopped in an episode, or nil to start from the beginning.
    func resumePosition(subscriptionID: UUID, episodeID: String) -> Double? {
        let key = "\(subscriptionID.uuidString)|\(episodeID)"
        return podcastPlayHistory.first { $0.uniqueEpisodeKey == key }?.resumePosition
    }

    func removeFromHistory(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where podcastPlayHistory.indices.contains(index) {
            podcastPlayHistory.remove(at: index)
        }
        savePodcastHistory()
    }

    func removeFromHistory(_ entry: PodcastPlayHistoryEntry) {
        podcastPlayHistory.removeAll { $0.id == entry.id }
        savePodcastHistory()
    }

    /// Adds the queued and heard episodes of a backup that are not here yet. Returns how many heard ones were added.
    @discardableResult
    func restore(queue: [QueuedPodcastEpisode], history: [PodcastPlayHistoryEntry]) -> Int {
        let queued = Set(podcastQueue.map(\.uniqueEpisodeKey))
        podcastQueue.append(contentsOf: queue.filter { !queued.contains($0.uniqueEpisodeKey) })
        savePodcastQueue()

        let heard = Set(podcastPlayHistory.map(\.uniqueEpisodeKey))
        let missing = history.filter { !heard.contains($0.uniqueEpisodeKey) }
        podcastPlayHistory.append(contentsOf: missing)
        podcastPlayHistory.sort { $0.playedAt > $1.playedAt }
        savePodcastHistory()
        updateRemoteCommandAvailability()
        return missing.count
    }

    func clearPodcastHistory() {
        podcastPlayHistory.removeAll()
        savePodcastHistory()
    }

    func recordEpisodeStarted(subscriptionID: UUID, podcastName: String, episode: Episode) {
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        let existingPosition = podcastPlayHistory.first(where: { $0.uniqueEpisodeKey == key })?.lastPositionSeconds
        // 如果即将播放的单集正好在待播队列里，将其移出队列避免播完后重复再播同一集
        let oldCount = podcastQueue.count
        podcastQueue.removeAll { $0.uniqueEpisodeKey == key }
        if podcastQueue.count != oldCount {
            savePodcastQueue()
        }

        podcastPlayHistory.removeAll { $0.uniqueEpisodeKey == key }
        let entry = PodcastPlayHistoryEntry(
            subscriptionID: subscriptionID,
            podcastName: podcastName,
            episode: episode,
            playedAt: Date(),
            completed: false,
            lastPositionSeconds: existingPosition
        )
        podcastPlayHistory.insert(entry, at: 0)
        if podcastPlayHistory.count > 100 {
            podcastPlayHistory.removeLast(podcastPlayHistory.count - 100)
        }
        savePodcastHistory()
    }

    func saveCurrentPodcastProgress(force: Bool = false) {
        guard case .episode(let subscriptionID, _, let episode) = currentItem else { return }
        guard force || Date().timeIntervalSince(lastSavedHistoryProgressAt) >= 5 else { return }
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        guard let idx = podcastPlayHistory.firstIndex(where: { $0.uniqueEpisodeKey == key }),
              !podcastPlayHistory[idx].completed else { return }
        let sec = max(0, currentTime)
        guard sec.isFinite else { return }
        podcastPlayHistory[idx].lastPositionSeconds = sec
        lastSavedHistoryProgressAt = Date()
        savePodcastHistory()
    }

    func markEpisodeCompletedInHistory(subscriptionID: UUID, episodeID: String) {
        let key = "\(subscriptionID.uuidString)|\(episodeID)"
        guard let idx = podcastPlayHistory.firstIndex(where: { $0.uniqueEpisodeKey == key }) else { return }
        podcastPlayHistory[idx].completed = true
        podcastPlayHistory[idx].lastPositionSeconds = nil
        podcastPlayHistory[idx].playedAt = Date()
        savePodcastHistory()
    }

    func loadPodcastQueueAndHistory() {
        if let queueData = UserDefaults.standard.data(forKey: podcastQueueStorageKey),
           let decodedQueue = try? JSONDecoder().decode([QueuedPodcastEpisode].self, from: queueData) {
            podcastQueue = decodedQueue
        }
        if let historyData = UserDefaults.standard.data(forKey: podcastHistoryStorageKey),
           let decodedHistory = try? JSONDecoder().decode([PodcastPlayHistoryEntry].self, from: historyData) {
            podcastPlayHistory = decodedHistory
        }
        if let radioData = UserDefaults.standard.data(forKey: lastRadioStorageKey),
           let decodedRadio = try? JSONDecoder().decode(Subscription.self, from: radioData) {
            lastPlayedRadio = decodedRadio
        }
        lastRadioPlayedAt = UserDefaults.standard.object(forKey: lastRadioDateStorageKey) as? Date
    }

    func saveLastRadio() {
        guard let lastPlayedRadio,
              let data = try? JSONEncoder().encode(lastPlayedRadio) else { return }
        UserDefaults.standard.set(data, forKey: lastRadioStorageKey)
        UserDefaults.standard.set(lastRadioPlayedAt, forKey: lastRadioDateStorageKey)
    }

    private func savePodcastHistory() {
        guard let data = try? JSONEncoder().encode(podcastPlayHistory) else { return }
        UserDefaults.standard.set(data, forKey: podcastHistoryStorageKey)
    }
}
