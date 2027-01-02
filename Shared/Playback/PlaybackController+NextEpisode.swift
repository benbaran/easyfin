import AVFoundation
import CinewispCore

/// An episode that opens while the one before it still plays.
struct NextEpisodeOpening {
    struct Choices: Equatable {
        let languages: PlaybackLanguages
        let bitrate: Int
    }

    let itemID: String
    /// What it was opened with. If any of it changed since, the episode opens again.
    let choices: Choices
    let video: Task<OpenedVideo?, Never>
    let upkeep: Task<Void, Never>
}

/// Opens the next episode, or the next part of a movie, during the last minute, so it starts without a wait.
extension PlaybackController {
    private var currentChoices: NextEpisodeOpening.Choices {
        NextEpisodeOpening.Choices(languages: preferencesStore.load().languages, bitrate: maxBitrate)
    }

    func openNextEpisodeIfNeeded() {
        guard nextOpening == nil, isInLastMinute, let player, let next = nextToOpen, canOpenAhead(after: player),
              localVideos?.video(for: next) == nil else { return }
        openAhead(next)
    }

    /// What will likely follow by itself.
    private var nextToOpen: JellyfinItem? {
        if let part = queue.nextPart { return part }
        guard shouldPromptForNextEpisode, sleepTimer != .endOfItem, !asksIfStillWatching,
              preferencesStore.load().autoplaysNextEpisode else { return nil }
        return nextEpisode
    }

    func openAhead(_ nextEpisode: JellyfinItem) {
        var request = request
        request.startTimeTicks = nextEpisode.part.map { _ in 0 }
        let video = Task { [request] () -> OpenedVideo? in
            // Without it, the episode only starts as slowly as any other.
            guard let plan = try? await opener.plan(for: nextEpisode, request, from: client), !Task.isCancelled else { return nil }
            let video = open(plan, subtitleDelay: 0)
            // Enough to start with. This one still needs the connection.
            video.player.currentItem?.preferredForwardBufferDuration = 15
            if plan.startTimeTicks > 0 {
                video.player.seek(to: CMTime(value: plan.startTimeTicks, timescale: Ticks.perSecond)) { _ in }
            }
            return video
        }
        nextOpening = NextEpisodeOpening(itemID: nextEpisode.id, choices: currentChoices, video: video, upkeep: keepNextEpisodeReady(video))
    }

    /// Everything here costs the library work or someone's data, so it only happens if the next video can start well.
    private func canOpenAhead(after player: AVPlayer) -> Bool {
        guard simulation == nil, !isMusic, !isOnTelevision, !recovery.usesServerSubtitlePlaylists, !recovery.convertsVideo,
              player.timeControlStatus == .playing, !NetworkConditions.shared.isDataLimited else { return false }
        return secondsAhead(in: player) >= min(20, duration - currentPlaybackSeconds - 2)
    }

    /// The server throws a stream away after a minute without news, and the credits and the countdown can take longer.
    private func keepNextEpisodeReady(_ video: Task<OpenedVideo?, Never>) -> Task<Void, Never> {
        Task { [weak self, client, minute] in
            guard let plan = await video.value?.plan else { return }
            for _ in 0..<20 {
                try? await Task.sleep(for: minute / 4)
                guard !Task.isCancelled else { return }
                try? await client.keepReady(plan)
            }
            // Nobody went on for five minutes.
            self?.forgetNextEpisode()
        }
    }

    /// Whether a video opens as it would right after the one before it.
    private func isFresh(_ request: PlaybackOpener.Request) -> Bool {
        request.audioStreamIndex == nil && request.subtitleStreamIndex == nil && request.mediaSourceID == nil
            && (request.startTimeTicks == nil || item.part != nil && request.startTimeTicks == 0)
    }

    /// The current title, if it was opened ahead of time and nothing changed since.
    func takeNextEpisode(for request: PlaybackOpener.Request) async -> OpenedVideo? {
        guard isFresh(request), let opening = nextOpening else { return nil }
        guard opening.itemID == item.id, opening.choices == currentChoices, !recovery.usesServerSubtitlePlaylists else {
            forgetNextEpisode()
            return nil
        }
        nextOpening = nil
        opening.upkeep.cancel()
        guard let video = await opening.video.value else { return nil }
        guard video.player.currentItem?.status != .failed else {
            opener.discard(video, from: client)
            return nil
        }
        video.player.currentItem?.preferredForwardBufferDuration = 0
        return video
    }

    func forgetNextEpisode() {
        guard let opening = nextOpening else { return }
        nextOpening = nil
        opening.upkeep.cancel()
        opening.video.cancel()
        Task {
            if let video = await opening.video.value {
                opener.discard(video, from: client)
            }
        }
    }
}
