import AVFoundation
import CinewispCore

/// A video whose first part is loading, or already here.
@MainActor
struct OpenedVideo {
    let plan: PlaybackPlan
    let player: AVPlayer
    let playlistLoader: SubtitlePlaylistLoader?
}

/// Asks the library how to play a title, and opens it.
extension PlaybackController {
    /// Someone may have watched further on another device since this list was loaded. Starting at the old place would
    /// also save it over the new one.
    private func latestPosition(of item: JellyfinItem) async -> Int64? {
        guard !isMusic, localVideos?.video(for: item) == nil else { return nil }
        // The place from the list is better than a long wait.
        return await answerSoon { [client] in try await client.position(of: item.id) } ?? nil
    }

    private func answerSoon<Answer: Sendable>(_ ask: @escaping @Sendable () async throws -> Answer) async -> Answer? {
        let question = Task { try? await ask() }
        let limit = Task { [second] in
            try await Task.sleep(for: second * 2)
            question.cancel()
        }
        defer { limit.cancel() }
        return await question.value
    }

    /// What to start with when nobody picked a language in the app.
    private func expectedLanguages(besides chosen: PlaybackLanguages) async -> ExpectedLanguages? {
        guard !isMusic, chosen.audio == nil else { return nil }
        if accountLanguages == nil {
            accountLanguages = await answerSoon { [client] in try await client.accountLanguages() }
        }
        return ExpectedLanguages(device: deviceLanguages, account: accountLanguages ?? AccountLanguages())
    }

    func requestPlan(
        for item: JellyfinItem,
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        startTimeTicks: Int64?,
        mediaSourceID: String?
    ) async throws -> PlaybackPlan {
        let preferences = preferencesStore.load()
        if let local = localVideos?.video(for: item) {
            return PlaybackPlan(
                itemID: item.id,
                url: local.url,
                mediaSourceID: local.mediaSourceID,
                playSessionID: nil,
                playMethod: "DirectPlay",
                startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0,
                subtitleTracks: local.subtitles,
                selectedSubtitleIndex: subtitleStreamIndex ?? preferences.languages.subtitleIndex(in: local.subtitles)
            )
        }
        async let expected = expectedLanguages(besides: preferences.languages)
        let latestPosition = startTimeTicks == nil ? await latestPosition(of: item) : nil
        return try await client.playbackPlan(
            for: item,
            startTimeTicks: startTimeTicks ?? latestPosition,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            mediaSourceID: mediaSourceID,
            preferredCopyID: copyStore.copyID(for: item.id, userID: client.session.userID),
            languages: isMusic ? PlaybackLanguages() : preferences.languages,
            expectedLanguages: await expected,
            maxBitrate: maxBitrate,
            usesServerSubtitlePlaylists: usesServerSubtitlePlaylists,
            choosesOriginalTracks: usesOriginalTracks && !isMusic && !usesServerSubtitlePlaylists,
            convertsVideo: convertsVideo
        )
    }

    var maxBitrate: Int {
        videoQuality.maxBitrate(isDataLimited: NetworkConditions.shared.isDataLimited)
    }

    /// The player starts loading right away. Nothing here waits, because every wait delays the picture.
    func open(_ plan: PlaybackPlan, subtitleDelay: Double) -> OpenedVideo {
        let holdsOpening = plan.resumesMP4Stream && !isMusic && !usesServerSubtitlePlaylists
        let appPlaylist = plan.needsSubtitleCorrection || holdsOpening ? SubtitlePlaylist.appURL(for: plan.url) : nil
        var options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": client.mediaRequestHeaders]
        if appPlaylist != nil {
            options[AVURLAssetHTTPUserAgentKey] = SubtitlePlaylistLoader.userAgent
        }
        let asset = AVURLAsset(url: appPlaylist ?? plan.url, options: options)
        var playlistLoader: SubtitlePlaylistLoader?
        if appPlaylist != nil {
            // The asset doesn't keep its delegate.
            playlistLoader = SubtitlePlaylistLoader(
                headers: client.mediaRequestHeaders,
                delay: subtitleDelay,
                resumeSeconds: holdsOpening ? Double(plan.startTimeTicks) / 10_000_000 : 0
            )
            asset.resourceLoader.setDelegate(playlistLoader, queue: SubtitlePlaylistLoader.queue)
        }
        let playerItem = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: playerItem)
        if !isMusic {
            // The viewer's choices in this app decide the tracks, not the device language.
            player.appliesMediaSelectionCriteriaAutomatically = false
            if !plan.isOriginal {
                Task { await selectSubtitles(for: plan, in: asset, playerItem: playerItem) }
            }
        }
        return OpenedVideo(plan: plan, player: player, playlistLoader: playlistLoader)
    }

    /// The player can't find what someone chose in the original, so the library makes a stream that has it.
    func openAsStream() async {
        // Some libraries send the original whatever they're asked for.
        guard usesOriginalTracks else { return }
        usesOriginalTracks = false
        let episodes = unattendedEpisodes
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
        // Nobody touched anything.
        unattendedEpisodes = episodes
    }
}
