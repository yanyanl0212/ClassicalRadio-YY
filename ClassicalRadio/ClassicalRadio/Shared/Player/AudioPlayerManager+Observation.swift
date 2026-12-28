import Foundation
import AVFoundation

extension AudioPlayerManager {
    // MARK: - Observers

    func observe(player: AVPlayer, item: AVPlayerItem) {
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor in
                guard let self else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.errorMessage = nil
                    self.errorDetail = nil
                    self.updateDuration(from: observedItem)
                    if let position = self.pendingResumePosition {
                        self.seek(to: position)
                    }
                    if let currentItem = self.currentItem, currentItem.isLive, self.currentTrackTitle == nil {
                        self.inspectInitialAssetMetadata(from: observedItem, for: currentItem)
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    self.handlePlaybackFailure(for: observedItem, explicitError: observedItem.error)
                default:
                    break
                }
            }
        }

        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            Task { @MainActor in
                guard let self else { return }
                switch observedPlayer.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    self.isPlaying = true
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
                self.updateNowPlayingInfo()
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                if !self.isSeeking && self.pendingResumePosition == nil && time.seconds.isFinite {
                    self.currentTime = max(0, time.seconds)
                    self.syncActiveTranscriptCue(at: self.currentTime)
                    self.transcriber.playbackTimeChanged(self.currentTime)
                    self.saveCurrentPodcastProgress()
                }
                if let current = self.player?.currentItem {
                    self.updateDuration(from: current)
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let currentItem = self.currentItem else { return }
                if case .episode(let subID, _, let episode) = currentItem {
                    self.markEpisodeCompletedInHistory(subscriptionID: subID, episodeID: episode.id)
                    // 播完当前单集后，按最新播放列表顺序自动连播下一集
                    if self.playNextInQueue() {
                        self.itemStartedByItself = self.currentItem
                        return
                    }
                    self.isPlaying = false
                    self.currentTime = self.duration
                    self.transcriber.handlePlaybackPaused()
                    self.updateNowPlayingInfo()
                } else if case .recording = currentItem {
                    // Back to the start, so the play button works again.
                    self.pause()
                    self.seek(to: 0)
                }
            }
        }

        failedToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor in
                guard let self else { return }
                self.handlePlaybackFailure(for: item, explicitError: err ?? item.error)
            }
        }
    }

    func teardownPlayerObservers() {
        if let token = timeObserverToken, let player {
            player.removeTimeObserver(token)
        }
        timeObserverToken = nil
        statusObserver?.invalidate()
        statusObserver = nil
        timeControlObserver?.invalidate()
        timeControlObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if let failedToEndObserver {
            NotificationCenter.default.removeObserver(failedToEndObserver)
        }
        failedToEndObserver = nil
        if let metadataOutput, let current = player?.currentItem {
            current.remove(metadataOutput)
        }
        metadataOutput = nil
        metadataDelegate = nil
    }

    // MARK: - Audio Session & System Integration

    func configureAudioSession() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            try session.setActive(true)
        } catch {
            print("[ClassicalRadio][AudioSession] \(error)")
            errorMessage = "现在播不了声音，过一会儿再试"
        }
        #endif
    }

    func observeSystemEvents() {
        #if os(iOS)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }

            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                        if options.contains(.shouldResume), let player = self.player {
                            self.resumePlayback(on: player)
                        }
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
                return
            }

            if reason == .oldDeviceUnavailable {
                Task { @MainActor in
                    self?.pause()
                }
            }
        }
        #endif
    }
}
