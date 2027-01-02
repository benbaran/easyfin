@preconcurrency import AVFoundation
import CinewispCore

/// What happens when a video breaks off: opening it again, or explaining the problem.
extension PlaybackController {
    /// What to tell the viewer, or `nil` when the app already asks them to sign in again.
    func message(for error: Error) -> String? {
        error is PlaybackProblem ? Self.message(for: error) : handleFailure(error)
    }

    static func message(for error: Error) -> String {
        (error as? PlaybackProblem)?.errorDescription ?? UserFacingError.message(for: error)
    }

    /// The system also logs every part that isn't ready within a few seconds, which is normal during a conversion.
    static func isRefusal(_ event: AVPlayerItemErrorLogEvent) -> Bool {
        // Not allowed, not found, and a mistake in the library.
        event.errorDomain == "CoreMediaErrorDomain" && [-12_660, -12_938, -16_847].contains(event.errorStatusCode)
    }

    /// Whether the library says that the next part of the video doesn't exist, instead of having trouble making it.
    private var isPartNotFound: Bool {
        guard let event = player?.currentItem?.errorLog()?.events.last(where: Self.isRefusal) else { return false }
        return event.errorStatusCode == -12_938
    }

    static func isConnectionProblem(_ error: Error) -> Bool {
        switch error as? JellyfinClientError {
        case .transport, .notConnected: true
        default: false
        }
    }

    /// Opens the video again where it broke off, and only bothers the viewer when that doesn't help.
    func handlePlaybackFailure(_ error: Error?) {
        // Nobody misses anything once the video is over.
        guard finishedItemID != item.id else { return }
        Diagnostics.record("Playback", in: .playback, error: error)
        var problem = error as? PlaybackProblem
            ?? error.flatMap { PlaybackProblem(systemError: $0, isConverted: isConverted) }
        // The system may call the same gap an early end or a failure. Either way, skipping ahead helps.
        if problem == .conversionFailed, hasPlayed, isPartNotFound {
            problem = .partMissing
        }
        if problem == .otherScreen, subtitlePlaylistLoader != nil {
            // The system may refuse playlists that this app corrected before it says that the video moved.
            if !recovery.usesServerSubtitlePlaylists {
                Task { await movedToAnotherScreen(true) }
            }
            return
        }
        let situation = PlaybackRecovery.Situation(
            isConverted: isConverted, isMusic: isMusic, correctsSubtitles: subtitlePlaylistLoader != nil
        )
        guard simulation == nil, !isLocal,
              case .openAgain(let afterAWhile) = recovery.next(after: problem, in: situation) else {
            showFailure(problem ?? error)
            Task { await lookForMissingEnd() }
            return
        }
        reconnect(after: afterAWhile ? second * 2 : .zero)
    }

    /// Skipping ahead or trying again doesn't help when the library's file is incomplete, and nothing follows.
    private func lookForMissingEnd() async {
        guard let shown = problem, shown == .partMissing || shown == .conversionFailed, hasPlayed, let playbackPlan,
              case let position = currentPlaybackSeconds,
              // The player reads ahead, and may fail long before it shows the last picture that's there.
              await client.isIncomplete(playbackPlan.url),
              // Someone may have tried again, or chosen something else.
              problem == shown, errorMessage != nil, currentPlaybackSeconds == position else { return }
        showFailure(PlaybackProblem.endMissing)
    }

    func reconnect(after delay: Duration = .zero) {
        recovery.brokeOff(at: currentPlaybackSeconds)
        // Someone who paused doesn't expect the sound to start.
        pausesWhenReady = pausesWhenReady || isPausedByViewer
        isReconnecting = true
        isBuffering = false
        let positionTicks = Ticks.count(in: currentPlaybackSeconds)
        let mediaSourceID = playbackPlan?.mediaSourceID ?? retryMediaSourceID
        reconnection?.cancel()
        reconnection = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            await self.preparePlayback(
                audioStreamIndex: self.selectedAudioIndex,
                subtitleStreamIndex: self.selectedSubtitleIndex,
                startTimeTicks: positionTicks,
                mediaSourceID: mediaSourceID
            )
        }
    }

    func endReconnection() {
        reconnection?.cancel()
        reconnection = nil
        isReconnecting = false
    }

    func showFailure(_ error: Error?) {
        // An answer that's still on its way must not start the video behind the explanation.
        _ = preparationGeneration.begin()
        endReconnection()
        isPreparing = false
        player?.pause()
        isPlaying = false
        isBuffering = false
        // A video that never opened still starts where it was going to.
        if playbackPlan != nil {
            retryPositionTicks = Ticks.count(in: currentPlaybackSeconds)
        }
        retryMediaSourceID = playbackPlan?.mediaSourceID ?? retryMediaSourceID
        // Trying the same thing again may fail again.
        recovery.usesServerSubtitlePlaylists = recovery.usesServerSubtitlePlaylists || subtitlePlaylistLoader != nil
        problem = isLocal ? .brokenDownload : error as? PlaybackProblem
        errorMessage = (problem ?? error).map(Self.message) ?? "Playback was interrupted. Try again."
    }

    var errorTitle: String {
        let subject = isMusic ? "This song" : "This video"
        return hasPlayed ? "\(subject) stopped" : "\(subject) couldn't start"
    }

    private var canLowerQuality: Bool {
        !isMusic && !isLocal && maxBitrate > VideoQuality.saveData.maxBitrate(isDataLimited: true)
    }

    /// Whether to suggest a smaller picture, because the wait or the problem may be due to its size.
    var offersLowerQuality: Bool {
        guard canLowerQuality else { return false }
        if simulation?.playbackWait != nil { return true }
        if errorMessage != nil {
            return problem?.mayPassWithLowerQuality == true
        }
        return waiting.isLong && waiting.wait?.isShorterWithLowerQuality == true
    }

    /// Continues this video with a smaller picture, without changing the viewer's usual choice.
    func lowerQuality() async {
        isQualityLowered = true
        videoQuality = .saveData
        await openAgain(at: currentPlaybackSeconds)
    }

    /// Moves past a part that's damaged.
    func skipAhead() async {
        await openAgain(at: min(currentPlaybackSeconds + 30, max((playbackPlan?.duration ?? duration) - 5, currentPlaybackSeconds)))
    }

    private func openAgain(at seconds: Double) async {
        endReconnection()
        recovery.forgetAttempts()
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            startTimeTicks: Ticks.count(in: seconds),
            mediaSourceID: playbackPlan?.mediaSourceID ?? retryMediaSourceID
        )
    }

    /// Apple's player can play the sound of a video without its picture, and doesn't call that a problem.
    func checkPicture(of player: AVPlayer) {
        guard let hasPicture, !isMusic, !isLocal, let playbackPlan, !playbackPlan.isConverted, !recovery.convertsVideo,
              !hasPicture(), AppActivity.isInFront else {
            secondsWithoutPicture = 0
            return
        }
        secondsWithoutPicture += 1
        if secondsWithoutPicture >= 5 {
            secondsWithoutPicture = 0
            handlePlaybackFailure(PlaybackProblem.unreadable)
        }
    }

    /// Apple's player also leaves out sound that it can't read, and doesn't call that a problem either.
    func checkSound(of plan: PlaybackPlan) async {
        guard plan.isOriginal, !plan.audioTracks.isEmpty, !isMusic, !isLocal, let playerItem = player?.currentItem,
              let sounds = try? await playerItem.asset.loadTracks(withMediaType: .audio), sounds.isEmpty,
              playerItem === player?.currentItem, recovery.nextWhenSilent() else { return }
        Diagnostics.record("Finding sound in the original", in: .playback, error: nil)
        let episodes = unattendedEpisodes
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
        // Nobody touched anything.
        unattendedEpisodes = episodes
    }

    /// The player even shortens the length of a video to match what it got.
    var endedTooEarly: Bool {
        guard !isMusic, !isLocal, simulation == nil, let player, let length = playbackPlan?.duration else { return false }
        return recovery.isRestMissing(at: player.currentTime().seconds, of: length)
    }
}
