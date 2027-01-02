import AVFoundation
import CinewispCore

/// A video whose first part is loading, or already here.
@MainActor
struct OpenedVideo {
    let plan: PlaybackPlan
    let player: AVPlayer
    let playlistLoader: SubtitlePlaylistLoader?
}

/// Asks the library how to play a title, and opens it. It knows nothing about what plays now, so the next episode can
/// open in the same way.
@MainActor
final class PlaybackOpener {
    /// What to open, where a viewer or an earlier problem decided it. Everything else follows from the settings.
    struct Request {
        var audioStreamIndex: Int?
        var subtitleStreamIndex: Int?
        var startTimeTicks: Int64?
        var mediaSourceID: String?
        var maxBitrate: Int
        var conversion = PlaybackConversion.asNeeded
        var usesOriginalTracks = true
        var usesServerSubtitlePlaylists = false
    }

    private let preferencesStore: PlaybackPreferencesStore
    private let copyStore: VideoCopyStore
    private weak var localVideos: (any LocalVideos)?
    /// What the device is set to, such as "pt-BR".
    private let deviceLanguages: [String]
    /// Asked once, because hardly anyone changes this while watching.
    private var accountLanguages: AccountLanguages?
    private let second: Duration

    init(
        preferencesStore: PlaybackPreferencesStore,
        copyStore: VideoCopyStore,
        localVideos: (any LocalVideos)?,
        deviceLanguages: [String],
        second: Duration
    ) {
        self.preferencesStore = preferencesStore
        self.copyStore = copyStore
        self.localVideos = localVideos
        self.deviceLanguages = deviceLanguages
        self.second = second
    }

    // MARK: Asking

    /// The files to play for a title. Without a connection, it's those that are here.
    func parts(of item: JellyfinItem, from client: JellyfinClient) async throws -> [JellyfinItem] {
        let local = localVideos?.parts(of: item) ?? []
        guard !local.isEmpty else { return try await client.parts(of: item) }
        return await answerSoon { try await client.parts(of: item) } ?? local
    }

    func plan(for item: JellyfinItem, _ request: Request, from client: JellyfinClient) async throws -> PlaybackPlan {
        let preferences = preferencesStore.load()
        if let local = localVideos?.video(for: item) {
            return PlaybackPlan(
                itemID: item.id,
                url: local.url,
                mediaSourceID: local.mediaSourceID,
                playSessionID: nil,
                playMethod: "DirectPlay",
                startTimeTicks: request.startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0,
                subtitleTracks: local.subtitles,
                selectedSubtitleIndex: request.subtitleStreamIndex ?? preferences.languages.subtitleIndex(in: local.subtitles)
            )
        }
        async let expected = expectedLanguages(for: item, besides: preferences.languages, from: client)
        let latestPosition = request.startTimeTicks == nil ? await latestPosition(of: item, from: client) : nil
        return try await client.playbackPlan(
            for: item,
            startTimeTicks: request.startTimeTicks ?? latestPosition,
            audioStreamIndex: request.audioStreamIndex,
            subtitleStreamIndex: request.subtitleStreamIndex,
            mediaSourceID: request.mediaSourceID,
            preferredCopyID: copyStore.copyID(for: item.id, userID: client.session.userID),
            languages: item.isSong ? PlaybackLanguages() : preferences.languages,
            expectedLanguages: await expected,
            maxBitrate: request.maxBitrate,
            usesServerSubtitlePlaylists: request.usesServerSubtitlePlaylists,
            choosesOriginalTracks: request.usesOriginalTracks && !item.isSong && !request.usesServerSubtitlePlaylists,
            conversion: request.conversion
        )
    }

    /// Someone may have watched further on another device since this list was loaded. Starting at the old place would
    /// also save it over the new one.
    private func latestPosition(of item: JellyfinItem, from client: JellyfinClient) async -> Int64? {
        guard !item.isSong else { return nil }
        // The place from the list is better than a long wait.
        return await answerSoon { try await client.position(of: item.id) } ?? nil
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
    private func expectedLanguages(
        for item: JellyfinItem, besides chosen: PlaybackLanguages, from client: JellyfinClient
    ) async -> ExpectedLanguages? {
        guard !item.isSong, chosen.audio == nil else { return nil }
        if accountLanguages == nil {
            accountLanguages = await answerSoon { try await client.accountLanguages() }
        }
        return ExpectedLanguages(device: deviceLanguages, account: accountLanguages ?? AccountLanguages())
    }

    // MARK: Opening

    /// The player starts loading right away. Nothing here waits, because every wait delays the picture.
    func open(
        _ plan: PlaybackPlan,
        isMusic: Bool,
        subtitleDelay: Double,
        usesServerSubtitlePlaylists: Bool,
        from client: JellyfinClient
    ) -> OpenedVideo {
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
                resumeSeconds: holdsOpening ? Ticks.seconds(plan.startTimeTicks) : 0
            )
            asset.resourceLoader.setDelegate(playlistLoader, queue: SubtitlePlaylistLoader.queue)
        }
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        if !isMusic {
            // The viewer's choices in this app decide the tracks, not the device language.
            player.appliesMediaSelectionCriteriaAutomatically = false
        }
        return OpenedVideo(plan: plan, player: player, playlistLoader: playlistLoader)
    }

    /// Ends a video that nobody saw.
    func discard(_ video: OpenedVideo, from client: JellyfinClient) {
        video.playlistLoader?.stop()
        (video.player.currentItem?.asset as? AVURLAsset)?.cancelLoading()
        video.player.replaceCurrentItem(with: nil)
        Task {
            // The library also throws it away by itself after a while.
            try? await client.discard(video.plan)
        }
    }
}
