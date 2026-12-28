import Foundation

extension AudioPlayerManager {
    // MARK: - 播客播放列表（Up Next 队列）与播放历史

    /// 将指定播客单集插入「下一集播放」（队列首位，紧随当前正在播放的单集之后）
    func playNext(episode: Episode, from subscription: Subscription) {
        playNext(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode)
    }

    func playNext(subscriptionID: UUID, podcastName: String, episode: Episode) {
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        podcastQueue.removeAll { $0.uniqueEpisodeKey == key }
        let entry = QueuedPodcastEpisode(
            subscriptionID: subscriptionID,
            podcastName: podcastName,
            episode: episode
        )
        podcastQueue.insert(entry, at: 0)
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    /// 将指定播客单集按先加先播（FIFO）顺序追加到播放列表末尾；若已在队列中则保留原有顺位不打乱队列
    func appendToQueue(episode: Episode, from subscription: Subscription) {
        appendToQueue(subscriptionID: subscription.id, podcastName: subscription.name, episode: episode)
    }

    func appendToQueue(subscriptionID: UUID, podcastName: String, episode: Episode) {
        let key = "\(subscriptionID.uuidString)|\(episode.id)"
        guard !podcastQueue.contains(where: { $0.uniqueEpisodeKey == key }) else {
            return
        }
        let entry = QueuedPodcastEpisode(
            subscriptionID: subscriptionID,
            podcastName: podcastName,
            episode: episode
        )
        podcastQueue.append(entry)
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func queuePosition(subscriptionID: UUID, episodeID: String) -> Int? {
        let key = "\(subscriptionID.uuidString)|\(episodeID)"
        guard let idx = podcastQueue.firstIndex(where: { $0.uniqueEpisodeKey == key }) else {
            return nil
        }
        return idx + 1
    }

    func removeFromQueue(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where podcastQueue.indices.contains(index) {
            podcastQueue.remove(at: index)
        }
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func removeFromQueue(_ entry: QueuedPodcastEpisode) {
        podcastQueue.removeAll { $0.id == entry.id }
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func moveQueueItems(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().compactMap { podcastQueue.indices.contains($0) ? podcastQueue[$0] : nil }
        guard !moving.isEmpty else { return }
        var adjustedDestination = destination
        for index in source where index < destination {
            adjustedDestination -= 1
        }
        for index in source.sorted(by: >) where podcastQueue.indices.contains(index) {
            podcastQueue.remove(at: index)
        }
        let clamped = max(0, min(adjustedDestination, podcastQueue.count))
        podcastQueue.insert(contentsOf: moving, at: clamped)
        savePodcastQueue()
    }

    func moveQueueItemUp(_ entry: QueuedPodcastEpisode) {
        guard let idx = podcastQueue.firstIndex(where: { $0.id == entry.id }), idx > 0 else { return }
        podcastQueue.swapAt(idx, idx - 1)
        savePodcastQueue()
    }

    func moveQueueItemDown(_ entry: QueuedPodcastEpisode) {
        guard let idx = podcastQueue.firstIndex(where: { $0.id == entry.id }),
              idx + 1 < podcastQueue.count else { return }
        podcastQueue.swapAt(idx, idx + 1)
        savePodcastQueue()
    }

    func clearPodcastQueue() {
        podcastQueue.removeAll()
        savePodcastQueue()
        updateRemoteCommandAvailability()
    }

    func playQueuedEpisode(_ entry: QueuedPodcastEpisode) {
        podcastQueue.removeAll { $0.id == entry.id }
        savePodcastQueue()
        startPlayback(item: .episode(
            subscriptionID: entry.subscriptionID,
            podcastName: entry.podcastName,
            episode: entry.episode
        ))
    }

    @discardableResult
    func playNextInQueue() -> Bool {
        guard !podcastQueue.isEmpty else { return false }
        let next = podcastQueue.removeFirst()
        savePodcastQueue()
        startPlayback(item: .episode(
            subscriptionID: next.subscriptionID,
            podcastName: next.podcastName,
            episode: next.episode
        ))
        return true
    }

    func savePodcastQueue() {
        guard let data = try? JSONEncoder().encode(podcastQueue) else { return }
        UserDefaults.standard.set(data, forKey: podcastQueueStorageKey)
    }
}
