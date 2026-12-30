@preconcurrency import AVFoundation
import CinewispCore

/// Follows the system's player, and tells the server how far the viewer got.
extension PlaybackController {
    /// The system pauses a video that breaks off, just before saying so.
    var isPausedByViewer: Bool {
        pausedAt.map { ContinuousClock.now - $0 > .seconds(1) } ?? false
    }

    func watchProgress(of player: AVPlayer) {
        observers.watchTime(of: player, every: 10) { [weak self] seconds, player in
            guard let self, player === self.player else { return }
            remoteControls.update(player: player)
            reportProgress(of: player, at: seconds)
        }
        observers.watchTime(of: player, every: 1) { [weak self] seconds, player in
            await self?.updatePosition(seconds: seconds, player: player)
        }
    }

    private func reportProgress(of player: AVPlayer, at seconds: Double) {
        // While moving, the player still says where it was.
        guard pendingSeeks == 0, let plan = playbackPlan else { return }
        let isPaused = player.timeControlStatus == .paused
        let progress = saveLocalPlace(at: seconds)
        Task { [client, startReport, weak localVideos] in
            await startReport?.value
            do {
                try await client.reportPlaybackProgress(plan, positionTicks: Int64(seconds * 10_000_000), isPaused: isPaused)
                // The server only marks a video as watched once it stops.
                if let progress, !progress.isPlayed {
                    localVideos?.serverKnows(progress)
                }
            } catch {
                // A download's place is sent later. Another video reports again in a moment.
            }
        }
    }

    /// The system can end the app at any time, and nobody but this device may know where a download was.
    @discardableResult
    private func saveLocalPlace(at seconds: Double) -> OfflineProgress? {
        guard isLocal, hasPlayed, let playbackPlan else { return nil }
        return localVideos?.stopped(itemID: playbackPlan.itemID, at: seconds)
    }

    private func updatePosition(seconds: Double, player: AVPlayer) async {
        guard player === self.player else { return }
        keepSubtitlesOn()
        if pendingSeeks == 0 {
            currentPlaybackSeconds = max(seconds, 0)
        }
        if player.timeControlStatus == .playing {
            hasPlayed = true
            isOpening = false
            if currentPlaybackSeconds > brokeOffSeconds + 10 {
                reconnections = 0
            }
            noteTelevision(for: player)
            checkPicture(of: player)
#if !os(tvOS)
            // Apple TV's player finds its own.
            previews.prepare(
                around: currentPlaybackSeconds,
                of: playbackContext.trickplay,
                ready: secondsAhead(in: player),
                left: duration - currentPlaybackSeconds,
                load: previewLoader
            )
#endif
            openNextEpisodeIfNeeded()
            // The viewer went back with the system's controls.
            finishedItemID = nil
            lastItemBeforeSleepID = nil
        }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if !isMusic, sleepTimer != .endOfItem, lastItemBeforeSleepID == nil,
           let duration = player.currentItem?.duration.seconds,
           duration.isFinite,
           seconds >= max(0, duration - 0.25), !endedTooEarly {
            await advancePlaylistIfNeeded()
        }
    }

    func observePlaybackStatus(_ player: AVPlayer) {
        audioSession.watch { [weak self] in self?.handle($0) }
        observers.watch(player) { [weak self] event, player in
            guard let self, player === self.player else { return }
            switch event {
            case .ended:
                await playbackEnded()
            case .failed(let error):
                handlePlaybackFailure(error)
            case .statusChanged:
                statusChanged(of: player)
            case .movedToAnotherScreen:
                // Changes may arrive out of order, so only the current state counts.
                noteTelevision(for: player)
                await movedToAnotherScreen(player.isExternalPlaybackActive)
            }
        }
    }

    private func statusChanged(of player: AVPlayer) {
        isPlaying = player.timeControlStatus != .paused
        pausedAt = isPlaying ? nil : pausedAt ?? .now
        if player.timeControlStatus == .playing {
            isReconnecting = false
            isOpening = false
        }
        keepPausedVideoReady(player)
        if player.timeControlStatus == .paused, player.currentItem?.status != .failed, finishedItemID == nil, !isNearEnd {
            // Someone paused with the system's own controls. A video that fails stops by itself.
            unattendedEpisodes = 0
            if pendingSeeks == 0 {
                saveLocalPlace(at: player.currentTime().seconds)
            }
        }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        keepSubtitlesOn()
    }

    /// The server throws a converted video away after a minute without news, and would have to start over. The player
    /// says nothing while it's paused.
    private func keepPausedVideoReady(_ player: AVPlayer) {
        guard player.timeControlStatus == .paused, !isMusic, !isLocal, simulation == nil else {
            pauseReports?.cancel()
            pauseReports = nil
            return
        }
        guard pauseReports == nil else { return }
        pauseReports = Task { [weak self, weak player, minute] in
            // Nobody comes back soon after that long, and the server needs its room.
            for _ in 0..<120 {
                try? await Task.sleep(for: minute / 4)
                guard !Task.isCancelled, let self, let player, player === self.player, finishedItemID == nil else { return }
                reportProgress(of: player, at: viewerPosition(in: player))
            }
        }
    }

    /// Another video needs a moment to reach the TV, so only a player that's already playing can say that it's not there.
    private func noteTelevision(for player: AVPlayer) {
        guard simulation == nil, !isMusic else { return }
        let isActive = player.isExternalPlaybackActive
        let name = isActive ? connectedTelevision : nil
        if isActive != isOnTelevision {
            isOnTelevision = isActive
        }
        if name != televisionName {
            televisionName = name
        }
    }

    /// A Mac doesn't say what its TVs are called.
    private var connectedTelevision: String? {
#if os(macOS)
        nil
#else
        AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }?.portName
#endif
    }

    /// AirPlay sends the other screen straight to the server, so it can't use playlists that this app corrected.
    func movedToAnotherScreen(_ isOnAnotherScreen: Bool) async {
        let hasOwnPlaylists = subtitlePlaylistLoader != nil && !usesServerSubtitlePlaylists
        // Whatever the app draws stays on this device, and not every TV finds the words and languages in a file.
        let hasSubtitles = drawnSubtitles.isRunning || playbackPlan?.isOriginal == true && (selectedSubtitleIndex ?? -1) >= 0
        let losesChoices = !isLocal && (hasSubtitles || choseOriginalSound)
        usesServerSubtitlePlaylists = isOnAnotherScreen
        if isOnAnotherScreen, hasOwnPlaylists || losesChoices {
            await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
        }
    }

    private var isNearEnd: Bool {
        duration > 0 && currentPlaybackSeconds >= duration - 2
    }

    private func playbackEnded() async {
        if endedTooEarly {
            handlePlaybackFailure(PlaybackProblem.partMissing)
            return
        }
        if sleepTimer == .endOfItem {
            sleepTimer = .off
            lastItemBeforeSleepID = item.id
            if isMusic {
                rewindMusic()
            }
        } else if !isMusic {
            finishedItemID = item.id
        } else if repeatMode == .one || (repeatMode == .all && playlist.count == 1) {
            await repeatSong()
        } else if canPlayNext {
            await playNext()
        } else {
            rewindMusic()
        }
    }

    /// Continues after a phone call or another app, as people expect from the system's own apps.
    func handle(_ event: PlaybackAudioSession.Event) {
        switch event {
        case .interrupted:
            resumesAfterInterruption = !isPausedByViewer && finishedItemID == nil && errorMessage == nil
        case .ended(let shouldResume):
            guard resumesAfterInterruption, shouldResume, let player, errorMessage == nil else { return }
            resumesAfterInterruption = false
            player.play()
            remoteControls.update(player: player)
        case .reset:
            guard player != nil, errorMessage == nil, simulation == nil else { return }
            reconnect()
        }
    }

    /// A player that failed, or hasn't reached its starting point yet, can report the beginning, which would erase
    /// the viewer's place.
    func viewerPosition(in player: AVPlayer) -> Double {
        let isLost = pendingSeeks > 0 || player.currentItem?.status == .failed
        let seconds = isLost ? currentPlaybackSeconds : player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }
}
