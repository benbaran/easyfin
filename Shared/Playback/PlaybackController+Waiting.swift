@preconcurrency import AVFoundation
import CinewispCore

/// Notices waits that will not end by themselves.
extension PlaybackController {
    /// The system can wait forever for a video that stopped arriving, and never says why.
    func watchWaiting() {
        guard errorMessage == nil, isPreparing || isBuffering || isReconnecting else {
            waiting.end()
            return
        }
        waiting.begin { [weak self] in
            self?.waitConditions ?? PlaybackWaitMonitor.Conditions()
        } isLibraryAnswering: { [weak self] in
            guard let self else { return true }
            let isAnswering = await isLibraryAnswering()
            if isAnswering {
                await checkEnd()
            }
            return isAnswering
        } onTrouble: { [weak self] trouble in
            self?.handle(trouble)
        }
    }

    private var waitConditions: PlaybackWaitMonitor.Conditions {
        let playerItem = player?.currentItem
        return PlaybackWaitMonitor.Conditions(
            // Another language or quality opens the video again, which says nothing about the connection.
            hasPlayed: hasPlayed && !isOpening && !isReconnecting,
            isConverting: isConverted,
            isReconnecting: isReconnecting && !recovery.convertsVideo,
            // Asking again while the library prepares the beginning would make it start over.
            canOpenAgain: player != nil && !isLocal && (playbackPlan?.isOriginal == true || hasPlayed && (!isOpening || isReconnecting)),
            received: playerItem?.loadedTimeRanges.reduce(0) { $0 + $1.timeRangeValue.duration.seconds } ?? 0,
            ready: secondsReady,
            isRestReady: isRestReady,
            refusals: playerItem?.errorLog()?.events.count { Self.isRefusal($0) } ?? 0
        )
    }

    private var secondsReady: Double {
        // A paused video isn't held back by the system.
        guard let player, isBuffering else { return 0 }
        return secondsAhead(in: player)
    }

    private var isRestReady: Bool {
        guard let player, let length = player.currentItem?.duration.seconds, length.isFinite, case let ready = secondsReady else { return false }
        return ready > 0 && player.currentTime().seconds + ready >= length - 0.5
    }

    /// How much of the video already arrived, from this moment on.
    func secondsAhead(in player: AVPlayer) -> Double {
        guard let ranges = player.currentItem?.loadedTimeRanges else { return 0 }
        let now = player.currentTime()
        return ranges.map(\.timeRangeValue).first { $0.containsTime(now) }.map { ($0.end - now).seconds } ?? 0
    }

    /// What to tell the viewer about the current wait.
    var shownWait: PlaybackWait? { simulation?.playbackWait ?? waiting.wait }

    private func isLibraryAnswering() async -> Bool {
        guard !isLocal, simulation == nil else { return true }
        let answer = Task { [client] in
            do {
                try await client.checkSignIn()
                return true
            } catch JellyfinClientError.transport, JellyfinClientError.notConnected {
                return false
            } catch {
                return !(error is CancellationError)
            }
        }
        let limit = Task { [second] in
            try? await Task.sleep(for: second * 4)
            answer.cancel()
        }
        defer { limit.cancel() }
        return await answer.value
    }

    /// An incomplete file ends before its stated length. Nobody has to wait for the rest then.
    private func checkEnd() async {
        guard let playbackPlan, !isMusic, !isLocal, !isPreparing, !isReconnecting, let waitingItem = player?.currentItem,
              await client.hasNothing(after: currentPlaybackSeconds, in: playbackPlan.url),
              // It may have continued meanwhile, or something else may play.
              isBuffering, waitingItem === player?.currentItem else { return }
        Diagnostics.record("Playback", in: .playback, error: PlaybackProblem.endMissing)
        showFailure(PlaybackProblem.endMissing)
    }

    func handle(_ trouble: PlaybackWaitMonitor.Trouble) {
        switch trouble {
        case .heldBack:
            player?.playImmediately(atRate: playbackSpeed)
        case .refused:
            handlePlaybackFailure(isConverted ? PlaybackProblem.conversionFailed : .fileUnavailable)
        case .stuck:
            if recovery.nextWhenStuck(isMusic: isMusic, isLibraryAnswering: waiting.wait != .unreachable) {
                reconnect()
            }
        case .tooSlow:
            let problem = isConverted && waiting.wait != .unreachable ? PlaybackProblem.conversionTooSlow : .tooSlow
            Diagnostics.record("Playback", in: .playback, error: problem)
            showFailure(problem)
        }
    }
}
