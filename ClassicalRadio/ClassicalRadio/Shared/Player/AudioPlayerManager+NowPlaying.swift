import Foundation
import MediaPlayer
#if os(macOS)
import AppKit
#endif

extension AudioPlayerManager {
    func configureRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, self.currentItem != nil, let player = self.player else { return }
                self.resumePlayback(on: player)
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pause()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.togglePlayPause()
            }
            return .success
        }

        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                self?.skip(by: interval)
            }
            return .success
        }

        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                self?.skip(by: -interval)
            }
            return .success
        }

        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in
                self?.seek(to: positionEvent.positionTime)
            }
            return .success
        }

        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                _ = self?.playNextInQueue()
            }
            return .success
        }

        updateRemoteCommandAvailability()
    }

    func updateRemoteCommandAvailability() {
        let center = MPRemoteCommandCenter.shared()
        let isPodcast = currentItem.map { !$0.isLive } ?? false
        center.skipForwardCommand.isEnabled = isPodcast
        center.skipBackwardCommand.isEnabled = isPodcast
        center.changePlaybackPositionCommand.isEnabled = isPodcast
        center.nextTrackCommand.isEnabled = !podcastQueue.isEmpty
    }

    // MARK: - Cover

    func updateCover() {
        let cover = currentItem.map { item in
            Cover.playing(
                item,
                track: currentTrackTitle.flatMap(FavoriteTrackStore.shared.appleMusicLookup(for:)),
                podcastImage: PodcastCoverStore.shared.url(for: item.subscriptionID)
            )
        }
        guard cover != currentCover else { return }
        currentCover = cover

        // The lock screen gets the tile at once and the picture when it has loaded, as the mini bar does.
        artworkLoading?.cancel()
        nowPlayingArtwork = cover.flatMap { CoverTileView.image(of: $0.tile) }.map(Self.artwork)
        updateNowPlayingInfo()
        guard let url = cover?.imageURL else { return }
        artworkLoading = Task {
            guard let image = await CoverImageLoader.shared.image(for: url), !Task.isCancelled else { return }
            nowPlayingArtwork = Self.artwork(image)
            updateNowPlayingInfo()
        }
    }

    /// Not on the main actor: the system asks for the picture on a thread of its own.
    private nonisolated static func artwork(_ image: CGImage) -> MPMediaItemArtwork {
        #if os(iOS)
        let image = UIImage(cgImage: image)
        #else
        let image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        #endif
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func updateNowPlayingInfo() {
        guard let currentItem else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let activeRate: Double = isPlaying ? Double(currentItem.isLive ? 1.0 : playbackRate) : 0.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentItem.isLive ? (currentTrackTitle ?? currentItem.title) : currentItem.title,
            MPMediaItemPropertyArtist: currentItem.isLive ? currentItem.title : currentItem.subtitle,
            MPNowPlayingInfoPropertyPlaybackRate: activeRate,
            MPNowPlayingInfoPropertyIsLiveStream: currentItem.isLive
        ]
        if let nowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = nowPlayingArtwork
        }

        if !currentItem.isLive {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
            if duration > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = duration
            }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// The track a station is playing. Nil between tracks, when some stations send their own name and website.
    var shownTrackTitle: String? {
        guard let item = currentItem, item.isLive,
              let rawTitle = currentTrackTitle,
              !TrackTitleParts.isStationNotice(rawTitle, stationName: item.title) else { return nil }
        return rawTitle
    }

    /// One line under the name: the track on radio, the show for an episode.
    var nowPlayingLine: String {
        guard let item = currentItem else { return "" }
        if isBuffering {
            return "正在缓冲…"
        }
        guard item.isLive else { return item.subtitle }
        guard let rawTitle = shownTrackTitle else { return "暂时没有曲目信息" }
        let track = TrackTitleParts(rawTitle)
        return [track.title, track.artist].compactMap { $0 }.joined(separator: " · ")
    }
}
