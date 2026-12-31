@preconcurrency import AVFoundation
import CinewispCore
import CoreMedia

/// The viewer's buttons and the timeline.
extension PlaybackController {
    var activeSkipSegment: PlaybackSegment? {
        let currentTicks = Int64(currentPlaybackSeconds * 10_000_000)
        return playbackContext.segments.first {
            $0.actionTitle != nil && currentTicks >= $0.startTicks && currentTicks < $0.endTicks
        }
    }

    /// The length in seconds, or 0 while it's unknown.
    var duration: Double {
        if let seconds = player?.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 {
            return seconds
        }
        return Double(item.runTimeTicks ?? 0) / 10_000_000
    }

    func skip(by seconds: Double) {
        let end = duration > 0 ? duration : .infinity
        seek(to: min(max(currentPlaybackSeconds + seconds, 0), end))
    }

    func move(_ player: AVPlayer, to seconds: Double) {
        pendingSeeks += 1
        // Left to choose, the player can land 10 seconds away, which undoes a skip.
        let tolerance = CMTime(seconds: 1, preferredTimescale: 1_000)
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 1_000),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self, weak player] _ in
            Task { @MainActor in
                guard let self, let player, player === self.player else { return }
                self.pendingSeeks -= 1
            }
        }
    }

    func seek(to seconds: Double) {
        if let player {
            move(player, to: seconds)
        }
        currentPlaybackSeconds = seconds
        finishedItemID = nil
        lastItemBeforeSleepID = nil
        unattendedEpisodes = 0
        if simulation != nil, let durationTicks = item.runTimeTicks,
           seconds >= Double(durationTicks) / 10_000_000 - 1 {
            // Sample videos have no media, so choosing the last moment finishes them.
            finishedItemID = item.id
        }
        if simulation?.failsPlaybackAfterSeeking == true, !hasSimulatedFailure {
            hasSimulatedFailure = true
            handlePlaybackFailure(JellyfinClientError.transport("Fixture playback failure"))
        }
    }

    func togglePlayback() {
        guard let player else { return }
        unattendedEpisodes = 0
        if isPlaying {
            smallWindowResume = nil
            player.pause()
        } else {
            if !isMusic, duration > 0, currentPlaybackSeconds >= duration - 1 {
                // Playing a finished video starts it again.
                seek(to: 0)
            }
            player.play()
        }
        isPlaying.toggle()
        remoteControls.update(player: player)
    }

    func loadPreview(at seconds: Double) async {
        await previews.show(seconds, of: playbackContext.trickplay, load: previewLoader)
    }

    var previewLoader: PlaybackPreviews.Loader? {
        guard let plan = playbackPlan, let width = playbackContext.trickplay?.width else { return nil }
        return { [client] index in
            try? await client.trickplayTile(itemID: plan.itemID, tileIndex: index, width: width, mediaSourceID: plan.mediaSourceID)
        }
    }

    func updatePlaybackSpeed(_ speed: Float) {
        playbackSpeed = speed
        preferencesStore.update { $0.playbackSpeed = speed }
        player?.defaultRate = speed
        if player?.timeControlStatus == .playing {
            player?.rate = speed
        }
        if let player {
            remoteControls.update(player: player)
        }
    }
}
