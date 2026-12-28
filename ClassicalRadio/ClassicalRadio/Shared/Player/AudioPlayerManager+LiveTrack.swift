import Foundation
import AVFoundation

extension AudioPlayerManager {
    func attachMetadataOutput(to item: AVPlayerItem, for expectedItem: PlaybackItem) {
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        // 严格设为 0：让元数据尽量贴近当前实际播放时间点触发，不提前偏移
        output.advanceIntervalForDelegateInvocation = 0
        let delegate = StreamMetadataDelegate { [weak self] text in
            DispatchQueue.main.async {
                self?.updateLiveTrackTitle(text, for: expectedItem)
            }
        }
        output.setDelegate(delegate, queue: .main)
        item.add(output)
        metadataOutput = output
        metadataDelegate = delegate
    }

    /// 兜底：部分电台把首曲信息放在容器 metadata 而非 timedMetadata，readyToPlay 时立即读取一次
    func inspectInitialAssetMetadata(from playerItem: AVPlayerItem, for expectedItem: PlaybackItem) {
        Task { [weak self] in
            guard let items = try? await playerItem.asset.load(.metadata), !items.isEmpty else { return }
            if let extracted = await StreamMetadataDelegate.extractTrackTitle(from: items) {
                DispatchQueue.main.async {
                    self?.updateLiveTrackTitle(extracted, for: expectedItem)
                }
            }
        }
    }

    /// 独立的电台曲目主线程直更新入口：不经过任何字幕延迟队列、防抖或锁定状态
    private func updateLiveTrackTitle(_ rawText: String, for expectedItem: PlaybackItem) {
        guard currentItem == expectedItem else { return }

        let cleaned = rawText
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty,
              !Self.isLiveAdOrNoisePlaceholder(cleaned) else { return }

        // The track before it is over, so its name goes too.
        if TrackTitleParts.isPlayoutLabel(cleaned) {
            guard currentTrackTitle != nil else { return }
            currentTrackTitle = nil
            updateCover()
            updateNowPlayingInfo()
            return
        }

        // 同一首曲目重复推送时直接跳过，避免界面闪烁刷新
        if let existing = currentTrackTitle,
           existing.caseInsensitiveCompare(cleaned) == .orderedSame {
            return
        }

        // 新曲目一到，立刻替换当前曲目并写入独立的曲目历史（对相邻重复曲目做去重）
        currentTrackTitle = cleaned
        updateCover()

        if !TrackTitleParts.isStationNotice(cleaned, stationName: expectedItem.title) {
            TrackHistoryStore.shared.add(
                title: cleaned,
                stationID: expectedItem.subscriptionID,
                stationName: expectedItem.title
            )
            lookUpCover(ofTrack: cleaned, stationID: expectedItem.subscriptionID)
        }

        if let last = trackHistory.first,
           last.title.caseInsensitiveCompare(cleaned) == .orderedSame,
           last.stationName == expectedItem.title {
            updateNowPlayingInfo()
            return
        }

        trackHistory.insert(
            TrackHistoryEntry(
                title: cleaned,
                stationID: expectedItem.subscriptionID,
                stationName: expectedItem.title
            ),
            at: 0
        )
        if trackHistory.count > 100 {
            trackHistory.removeLast(trackHistory.count - 100)
        }
        updateNowPlayingInfo()
    }

    /// 过滤电台直播中常见的广告占位词或无意义提示，避免污染曲目参考与历史记录
    private static func isLiveAdOrNoisePlaceholder(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.count < 2 { return true }

        let exactBlocked: Set<String> = [
            "advert", "advertisement", "ad", "ads", "ad break", "adbreak",
            "commercial", "commercials", "commercial break", "sponsor", "sponsored",
            "underwriting", "break", "intermission", "station id", "id",
            "on air", "live", "unknown", "untitled", "n/a", "none", "null"
        ]
        if exactBlocked.contains(lower) {
            return true
        }

        let blockedPrefixes = ["advert:", "advert -", "commercial:", "sponsor:", "promo:"]
        if blockedPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return true
        }
        return false
    }

    /// Asks Apple Music once for each new track. The answer is kept under the track's name,
    /// so one that comes after the track has changed does not show.
    private func lookUpCover(ofTrack title: String, stationID: UUID) {
        Task {
            guard let url = await FavoriteTrackStore.shared.lookUpInAppleMusic(rawTitle: title)?.coverURL else { return }
            TrackHistoryStore.shared.setArtwork(url, title: title, stationID: stationID)
            updateCover()
        }
    }

    func copyTrackHistoryToClipboard() -> String {
        guard !trackHistory.isEmpty else { return "" }
        return trackHistory
            .map { "[\($0.formattedTime)] \($0.title) — \($0.stationName)" }
            .joined(separator: "\n")
    }
}
