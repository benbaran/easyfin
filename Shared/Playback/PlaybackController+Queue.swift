import CinewispCore
import Foundation

/// What plays next: the queue, the next episode, and the sleep timer.
extension PlaybackController {
    func cancelAutoplay() {
        finishedItemID = nil
        unattendedEpisodes = 0
    }

    func setSleepTimer(_ timer: SleepTimer) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimer = timer
        unattendedEpisodes = 0
        guard case .minutes(let minutes) = timer else { return }
        sleepTask = Task { [weak self, minute] in
            try? await Task.sleep(for: minute * minutes)
            guard !Task.isCancelled else { return }
            self?.fallAsleep()
        }
    }

    private func fallAsleep() {
        sleepTimer = .off
        sleepTask = nil
        // Stops a countdown to the next episode too.
        finishedItemID = nil
        pausesWhenReady = isPreparing || isReconnecting
        player?.pause()
        isPlaying = false
        if let player {
            remoteControls.update(player: player)
        }
    }

    var previousTrackAction: (@MainActor () -> Void)? {
        guard canPlayPrevious else { return nil }
        return { [weak self] in
            Task { await self?.playPrevious() }
        }
    }

    var nextTrackAction: (@MainActor () -> Void)? {
        guard canPlayNext else { return nil }
        return { [weak self] in
            Task { await self?.playNext() }
        }
    }

    var isShuffled: Bool { queue.isShuffled }
    var repeatMode: RepeatMode { queue.repeatMode }
    var canPlayPrevious: Bool { queue.previousIndex != nil }
    var canPlayNext: Bool { queue.nextIndex != nil }

    func setShuffled(_ isShuffled: Bool) {
        guard isShuffled != queue.isShuffled else { return }
        if isShuffled {
            queue.shuffle()
        } else {
            queue.restoreOrder()
        }
        updateTrackControls()
    }

    /// Adds the rest of a long list, which arrives while its first song already plays.
    func addToQueue(_ songs: [JellyfinItem]) {
        queue.append(songs)
        updateTrackControls()
    }

    func setRepeatMode(_ mode: RepeatMode) {
        queue.repeatMode = mode
        updateTrackControls()
    }

    /// The lock screen's buttons depend on what comes before and after the current song.
    private func updateTrackControls() {
        guard isMusic, player != nil else { return }
        remoteControls.updateTracks(previous: previousTrackAction, next: nextTrackAction)
    }

    func advancePlaylistIfNeeded() async {
        guard !queue.isAtEnd else { return }
        await playNext()
    }

    func playNext() async {
        guard let index = queue.nextIndex else { return }
        await playMusicTrack(at: index)
    }

    func playPrevious() async {
        guard let index = queue.previousIndex else { return }
        await playMusicTrack(at: index)
    }

    func playMusicTrack(at index: Int) async {
        guard playlist.indices.contains(index), index != currentPlaylistIndex else { return }
        await changeItem { $0.move(to: index) }
    }

    /// - Parameter isUnattended: Whether the countdown ended without anyone choosing.
    func playNextEpisode(isUnattended: Bool = false) async {
        guard let nextEpisode, !isAdvancingPlaylist else { return }
        unattendedEpisodes = isUnattended ? unattendedEpisodes + 1 : 0
        await changeItem { $0.continueWith(nextEpisode) }
    }

    private func changeItem(_ change: (inout PlaybackQueue) -> Void) async {
        guard !isAdvancingPlaylist else { return }
        isAdvancingPlaylist = true
        change(&queue)
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        subtitleDelay = 0
        hasPlayed = false
        brokeOffSeconds = 0
        await prepare(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    func repeatSong() async {
        guard let player else { return }
        await player.seek(to: .zero)
        // The song may have been changed or stopped meanwhile.
        guard player === self.player else { return }
        currentPlaybackSeconds = 0
        player.play()
        remoteControls.update(player: player)
    }

    /// Doesn't wait for the player to move, which may never happen if the song became unavailable.
    func rewindMusic() {
        player?.seek(to: .zero)
        player?.pause()
        isPlaying = false
    }

    func loadNextEpisode(for itemID: String) {
        nextEpisode = nil
        if let samples = AppState.samples {
            nextEpisode = samples.nextEpisode(after: item)
            return
        }
        Task {
            let episode = try? await client.nextEpisode(after: item)
            guard item.id == itemID else { return }
            nextEpisode = episode ?? localVideos?.nextEpisode(after: item)
        }
    }

    /// The episode to count down to, or `nil` while there's nothing to play next automatically.
    var autoplayEpisode: JellyfinItem? {
        guard finishedItemID == item.id,
              shouldPromptForNextEpisode,
              preferencesStore.load().autoplaysNextEpisode else {
            return nil
        }
        return nextEpisode
    }

    /// Whether to ask first, instead of counting down, because nobody has touched anything for a while.
    var asksIfStillWatching: Bool {
        unattendedEpisodes >= (AppState.samples?.unattendedEpisodeLimit ?? Self.unattendedEpisodeLimit)
    }

    var shouldPromptForNextEpisode: Bool {
        guard queue.isAtEnd,
              nextEpisode != nil,
              let durationTicks = item.runTimeTicks else {
            return false
        }
        let duration = Double(durationTicks) / 10_000_000
        return currentPlaybackSeconds >= max(0, duration - 60)
    }
}
