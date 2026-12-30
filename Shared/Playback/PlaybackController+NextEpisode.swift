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

/// Opens the next episode during the last minute, so it starts without a wait.
extension PlaybackController {
    private var currentChoices: NextEpisodeOpening.Choices {
        NextEpisodeOpening.Choices(languages: preferencesStore.load().languages, bitrate: maxBitrate)
    }

    func openNextEpisodeIfNeeded() {
        guard nextOpening == nil, shouldPromptForNextEpisode, let nextEpisode, let player,
              canOpenNextEpisode(after: player), localVideos?.video(for: nextEpisode) == nil else { return }
        openAhead(nextEpisode)
    }

    func openAhead(_ nextEpisode: JellyfinItem) {
        let video = Task { () -> OpenedVideo? in
            // Without it, the episode only starts as slowly as any other.
            guard let plan = try? await requestPlan(for: nextEpisode, audioStreamIndex: nil, subtitleStreamIndex: nil,
                                                    startTimeTicks: nil, mediaSourceID: nil), !Task.isCancelled else { return nil }
            let video = open(plan, subtitleDelay: 0)
            // Enough to start with. This one still needs the connection.
            video.player.currentItem?.preferredForwardBufferDuration = 15
            if plan.startTimeTicks > 0 {
                video.player.seek(to: CMTime(value: plan.startTimeTicks, timescale: 10_000_000)) { _ in }
            }
            return video
        }
        nextOpening = NextEpisodeOpening(itemID: nextEpisode.id, choices: currentChoices, video: video, upkeep: keepNextEpisodeReady(video))
    }

    /// Everything here costs the library work or someone's data, so it only happens if the next episode will likely play.
    private func canOpenNextEpisode(after player: AVPlayer) -> Bool {
        guard simulation == nil, !isMusic, !isOnTelevision, !usesServerSubtitlePlaylists, !convertsVideo,
              sleepTimer != .endOfItem, !asksIfStillWatching,
              player.timeControlStatus == .playing, !NetworkConditions.shared.isDataLimited,
              preferencesStore.load().autoplaysNextEpisode else { return false }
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

    /// The current title, if it was opened ahead of time and nothing changed since.
    func takeNextEpisode() async -> OpenedVideo? {
        guard let opening = nextOpening else { return nil }
        guard opening.itemID == item.id, opening.choices == currentChoices, !usesServerSubtitlePlaylists else {
            forgetNextEpisode()
            return nil
        }
        nextOpening = nil
        opening.upkeep.cancel()
        guard let video = await opening.video.value else { return nil }
        guard video.player.currentItem?.status != .failed else {
            discard(video)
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
                discard(video)
            }
        }
    }

    /// Ends a video that nobody saw.
    func discard(_ video: OpenedVideo) {
        video.playlistLoader?.stop()
        (video.player.currentItem?.asset as? AVURLAsset)?.cancelLoading()
        video.player.replaceCurrentItem(with: nil)
        Task { [client] in
            // The library also throws it away by itself after a while.
            try? await client.discard(video.plan)
        }
    }
}
