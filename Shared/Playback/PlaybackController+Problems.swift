@preconcurrency import AVFoundation
import CinewispCore

/// What happens when a video breaks off: opening it again, or explaining the problem.
extension PlaybackController {
    /// What to tell the viewer, or `nil` when the app already asks them to sign in again.
    func message(for error: Error) -> String? {
        error is PlaybackProblem ? Self.message(for: error) : presentableMessage(error)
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
            if !usesServerSubtitlePlaylists {
                Task { await movedToAnotherScreen(true) }
            }
            return
        }
        // Converting the same thing again rarely helps, but a lost connection may take more than one try.
        let limit = problem != nil && isConverted ? 1 : 2
        guard AppState.samples == nil, !isLocal, problem != .otherScreen, reconnections < limit else {
            showFailure(problem ?? error)
            return
        }
        reconnections += 1
        if !isMusic, problem != nil || reconnections == limit {
            // The file itself may be the problem, or how the app corrects its subtitles.
            convertsVideo = true
            usesServerSubtitlePlaylists = usesServerSubtitlePlaylists || subtitlePlaylistLoader != nil
        }
        searchesForServer = problem == nil
        reconnect(after: reconnections == 1 ? .zero : second * 2)
    }

    func reconnect(after delay: Duration = .zero) {
        brokeOffSeconds = currentPlaybackSeconds
        // Someone who paused doesn't expect the sound to start.
        pausesWhenReady = pausesWhenReady || isPausedByViewer
        isReconnecting = true
        isBuffering = false
        let positionTicks = Int64(currentPlaybackSeconds * 10_000_000)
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
        retryPositionTicks = Int64(currentPlaybackSeconds * 10_000_000)
        retryMediaSourceID = playbackPlan?.mediaSourceID ?? retryMediaSourceID
        // Trying the same thing again may fail again.
        usesServerSubtitlePlaylists = usesServerSubtitlePlaylists || subtitlePlaylistLoader != nil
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
        if AppState.samples?.playbackWait != nil { return true }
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
        reconnections = 0
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            startTimeTicks: Int64(seconds * 10_000_000),
            mediaSourceID: playbackPlan?.mediaSourceID ?? retryMediaSourceID
        )
    }

    /// Apple's player can play the sound of a video without its picture, and doesn't call that a problem.
    func checkPicture(of player: AVPlayer) {
        guard let hasPicture, !isMusic, !isLocal, let playbackPlan, !playbackPlan.isConverted, !convertsVideo,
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

    /// The player calls it the end when it can't get the rest of a video, and even shortens its length to match.
    var endedTooEarly: Bool {
        guard !isMusic, !isLocal, AppState.samples == nil, let player, let length = playbackPlan?.duration else { return false }
        let position = player.currentTime().seconds
        // The stated length is often a little off.
        guard length - position > max(1, min(30, length * 0.05)) else { return false }
        // It ended at the same moment twice, so near the end this is probably really all there is.
        let isRepeated = reconnections > 0 && abs(position - brokeOffSeconds) < 2
        return !(isRepeated && position > length * 0.9)
    }
}
