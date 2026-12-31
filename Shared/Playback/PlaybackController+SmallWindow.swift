@preconcurrency import AVFoundation
import CinewispCore

/// The small window over other apps, and the words that the app draws.
extension PlaybackController {
    /// Puts the words into the picture while the window is open, and takes them out again afterwards.
    func showWordsInSmallWindow() async {
        let previous = smallWindowChange
        let change = Task {
            // Two at once would each find the video paused by the other, and leave it so.
            await previous?.value
            await updateSmallWindow()
        }
        smallWindowChange = change
        await change.value
    }

    private func updateSmallWindow() async {
        guard let plan = playbackPlan, let playerItem = player?.currentItem else { return }
        guard plan.isOriginal else {
            await showStreamedWords(of: plan, in: playerItem)
            return
        }
        var composition: AVVideoComposition?
        if let cues = drawnSubtitles.cues, isFloating {
            composition = await WordsInPicture.composition(
                for: playerItem.asset, cues: cues, delay: subtitleDelay, percentOfPicture: subtitleAppearance.percentOfPicture ?? 4.5
            )
            // Someone may have closed the window, or chosen others.
            guard playerItem === player?.currentItem, isFloating, drawnSubtitles.cues == cues else { return }
        }
        guard let player, composition != nil || playerItem.videoComposition != nil else { return }
        let place = viewerPosition(in: player)
        let rate = wantedRate(of: player)
        pendingSeeks += 1
        // The player starts over whenever the picture is made in another way. Without a pause it can lose the picture,
        // and without preparing the first frames it can stand still.
        player.pause()
        playerItem.videoComposition = composition
        await player.seek(to: CMTime(seconds: place, preferredTimescale: 1_000), toleranceBefore: .zero, toleranceAfter: .zero)
        if rate > 0, player === self.player, player.status == .readyToPlay, playerItem.status == .readyToPlay, player.rate == 0 {
            await player.preroll(atRate: rate)
        }
        guard player === self.player else { return }
        pendingSeeks -= 1
        if rate > 0 {
            player.rate = rate
            smallWindowResume = (.now, rate)
        }
    }

    /// Just after the window opens, the player can pause for a moment by itself. Nobody should have to press play then.
    private func wantedRate(of player: AVPlayer) -> Float {
        guard player.rate == 0, let smallWindowResume, ContinuousClock.now - smallWindowResume.time < .seconds(1) else {
            return player.rate
        }
        return smallWindowResume.rate
    }

    /// Nothing can be added to the picture of a stream. It has the same words, even if someone moved them a little.
    private func showStreamedWords(of plan: PlaybackPlan, in playerItem: AVPlayerItem) async {
        guard drawnSubtitles.isRunning, plan.holdsTextSubtitles,
              let position = plan.subtitleTracks.filter(\.isText).firstIndex(where: { $0.index == selectedSubtitleIndex }),
              let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible),
              drawnSubtitles.isRunning, playerItem === player?.currentItem else { return }
        let options = group.options.filter { $0.mediaType == .subtitle }
        playerItem.select(isFloating && options.indices.contains(position) ? options[position] : nil, in: group)
    }
}
