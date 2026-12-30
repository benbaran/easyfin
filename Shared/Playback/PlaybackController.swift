@preconcurrency import AVFoundation
import CinewispCore
import CoreMedia
import Observation

/// Plays a video, or a queue of songs, and keeps the server up to date. Screens only show its state.
/// Its work is sorted into the `PlaybackController+…` files, and nothing outside those changes what's stored here.
@MainActor
@Observable
final class PlaybackController {
    /// How many episodes start by themselves before asking whether anyone is still watching.
    static let unattendedEpisodeLimit = 3
    private(set) var player: AVPlayer?
    var playbackPlan: PlaybackPlan?
    var errorMessage: String? {
        didSet { watchWaiting() }
    }
    /// What went wrong, when it's one of the things that a different choice may solve.
    var problem: PlaybackProblem?
    var selectedAudioIndex: Int?
    var selectedSubtitleIndex: Int?
    var playbackSpeed: Float = 1
    var subtitleAppearance: SubtitleAppearance = .standard
    /// How many seconds later to show the subtitles, or earlier if it's negative.
    var subtitleDelay = 0.0
    var canFindSubtitles = false
    var isFindingSubtitles = false
    var videoQuality: VideoQuality = .automatic
    private(set) var playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
    var currentPlaybackSeconds: Double = 0
    var isBuffering = false {
        didSet { watchWaiting() }
    }
    /// Explains every wait, and notices the ones that won't end by themselves.
    let waiting: PlaybackWaitMonitor
    /// Whether the video broke off and is opening again by itself.
    var isReconnecting = false {
        didSet { watchWaiting() }
    }
    var reconnection: Task<Void, Never>?
    /// How often the video opened again by itself without getting much further.
    var reconnections = 0
    var brokeOffSeconds = 0.0
    var searchesForServer = false
    /// Whether the library makes a new picture and sound, because the original didn't play.
    var convertsVideo = false
    var isQualityLowered = false
    /// Whether any of this video was shown.
    var hasPlayed = false
    var pausedAt: ContinuousClock.Instant?
    var resumesAfterInterruption = false
    /// Whether the picture is visible somewhere. Only the screen that shows the video knows.
    var hasPicture: (@MainActor () -> Bool)?
    var secondsWithoutPicture = 0
    var nextEpisode: JellyfinItem?
    var queue: PlaybackQueue
    var isAdvancingPlaylist = false
    var isPlaying = true
    /// The video that just played to its end, until the viewer goes back or cancels the countdown.
    var finishedItemID: String?
    var sleepTimer = SleepTimer.off
    var sleepTask: Task<Void, Never>?
    /// The item that ended with the sleep timer. Nothing follows it until the viewer chooses something.
    var lastItemBeforeSleepID: String?
    /// Whether the sleep timer ran out while the next item was still being prepared.
    var pausesWhenReady = false
    var isPreparing = false {
        didSet { watchWaiting() }
    }
    /// Episodes that started by themselves since the viewer last did something.
    var unattendedEpisodes = 0
    /// Finishes once the server knows that playback started. Every later report waits for it.
    var startReport: Task<Void, Never>?
    /// Finishes once the server knows where playback stopped.
    private(set) var stopReport: Task<Void, Never>?
    /// Where Try Again should begin, or `nil` to use the item's saved position.
    var retryPositionTicks: Int64?
    var retryMediaSourceID: String?
    var hasSimulatedFailure = false
    let previews = PlaybackPreviews()
    private var contextItemID: String?
    /// While the player moves, it still reports where it was.
    var pendingSeeks = 0
    let observers = PlayerObservers()
    var shownSubtitles: (group: AVMediaSelectionGroup, option: AVMediaSelectionOption)?
    var subtitlePlaylistLoader: SubtitlePlaylistLoader?
    /// Whether a TV shows the video over AirPlay, so this device is free for something else.
    var isOnTelevision = AppState.samples?.televisionName != nil
    /// What the TV is called, as in the list of AirPlay devices.
    var televisionName = AppState.samples?.televisionName
    /// Whether the video must play without `SubtitlePlaylist`, because of AirPlay or an earlier problem.
    var usesServerSubtitlePlaylists = false
    var preparationGeneration = PlaybackPreparationGeneration()
    let remoteControls = PlaybackRemoteControls()
    let preferencesStore: PlaybackPreferencesStore
    private let copyStore: VideoCopyStore
    weak var localVideos: (any LocalVideos)?
    /// Whether the video plays from this device.
    private(set) var isLocal = false
    let drawnSubtitles = DrawnSubtitles()
    let presentableMessage: @MainActor (Error) -> String?
    /// Tests use a shorter one.
    let minute: Duration
    let second: Duration
    let subtitleCheckPause: Duration
    /// What the device is set to, such as "pt-BR".
    private let deviceLanguages: [String]
    /// Asked once, because hardly anyone changes this while watching.
    private var accountLanguages: AccountLanguages?
    let audioSession: PlaybackAudioSession
    private(set) var client: JellyfinClient
    /// Finds the server again after a problem, because it may answer at another address now.
    private let findClient: @MainActor () async -> JellyfinClient?

    init(
        client: JellyfinClient,
        item: JellyfinItem,
        queue: [JellyfinItem] = [],
        fromBeginning: Bool = false,
        isShuffled: Bool = false,
        preferencesStore: PlaybackPreferencesStore = PlaybackPreferencesStore(),
        copyStore: VideoCopyStore = VideoCopyStore(),
        localVideos: (any LocalVideos)? = nil,
        minute: Duration = .seconds(60),
        second: Duration = .seconds(1),
        patience: Int = 45,
        isOffline: @escaping @MainActor () -> Bool = { NetworkConditions.shared.isOffline },
        subtitleCheckPause: Duration = .seconds(1),
        deviceLanguages: [String] = Locale.preferredLanguages,
        audioEvents: NotificationCenter = .default,
        findClient: @escaping @MainActor () async -> JellyfinClient? = { nil },
        presentableMessage: @escaping @MainActor (Error) -> String?
    ) {
        self.client = client
        self.preferencesStore = preferencesStore
        self.copyStore = copyStore
        self.localVideos = localVideos
        self.presentableMessage = presentableMessage
        self.minute = minute
        self.second = second
        waiting = PlaybackWaitMonitor(second: second, patience: patience, isOffline: isOffline)
        self.subtitleCheckPause = subtitleCheckPause
        self.deviceLanguages = deviceLanguages
        audioSession = PlaybackAudioSession(events: audioEvents)
        self.findClient = findClient
        self.queue = PlaybackQueue(items: queue.isEmpty ? [item] : queue, startingAt: item)
        if isShuffled {
            self.queue.shuffle()
        }
        if fromBeginning {
            retryPositionTicks = 0
        }
    }

    var item: JellyfinItem { queue.current }
    var playlist: [JellyfinItem] { queue.items }
    var currentPlaylistIndex: Int { queue.index }
    var isMusic: Bool { item.type == "Audio" }
    var previewImage: PlatformImage? { previews.image }
    var subtitleText: String? { drawnSubtitles.text }

    /// Ends playback for good. A video that's still being prepared won't start afterwards.
    func stop() {
        _ = preparationGeneration.begin()
        endReconnection()
        isPreparing = false
        setSleepTimer(.off)
        stopPlayer()
    }

    func prepare(startingFromCurrentItem: Bool = false) async {
        let preferences = preferencesStore.load()
        playbackSpeed = preferences.playbackSpeed
        subtitleAppearance = preferences.subtitleAppearance
        videoQuality = isQualityLowered ? .saveData : preferences.videoQuality
        endReconnection()
        reconnections = 0
        convertsVideo = false
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            startTimeTicks: startingFromCurrentItem ? nil : retryPositionTicks,
            mediaSourceID: startingFromCurrentItem ? nil : retryMediaSourceID
        )
    }

    func preparePlayback(
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        startTimeTicks: Int64? = nil,
        mediaSourceID: String? = nil
    ) async {
        let generation = preparationGeneration.begin()
        stopPlayer()
        isPreparing = true
        defer {
            if preparationGeneration.isCurrent(generation) {
                isPreparing = false
            }
        }
        if !isReconnecting {
            pausesWhenReady = false
        }
        finishedItemID = nil
        lastItemBeforeSleepID = nil
        retryPositionTicks = startTimeTicks
        retryMediaSourceID = mediaSourceID
        let searchesForServer = errorMessage != nil || searchesForServer
        self.searchesForServer = false
        errorMessage = nil
        problem = nil
        if searchesForServer, let found = await findClient() {
            guard preparationGeneration.isCurrent(generation) else { return }
            client = found
        }
        do {
            try audioSession.activate(forMusic: isMusic)
            if let samples = AppState.samples {
                prepareSample(from: samples, startTimeTicks: startTimeTicks, audioIndex: audioStreamIndex, subtitleIndex: subtitleStreamIndex)
                return
            }
            let plan = try await requestPlan(
                audioStreamIndex: audioStreamIndex,
                subtitleStreamIndex: subtitleStreamIndex,
                startTimeTicks: startTimeTicks,
                mediaSourceID: mediaSourceID
            )
            guard preparationGeneration.isCurrent(generation) else { return }
            let nextPlayer = makePlayer(for: plan)
            player = nextPlayer
            playbackPlan = plan
            selectedAudioIndex = plan.selectedAudioIndex
            selectedSubtitleIndex = plan.selectedSubtitleIndex
            currentPlaybackSeconds = Double(plan.startTimeTicks) / 10_000_000
            isPlaying = true
            watchProgress(of: nextPlayer)
            if !isMusic {
                loadPlaybackContext(for: item.id)
                checkSubtitlePermission()
                Task { await showLocalSubtitles(for: plan) }
            }
            startRemoteControls(for: nextPlayer)
            loadNextEpisode(for: plan.itemID)
            startReport = Task { [client] in
                try? await client.reportPlaybackStarted(plan)
            }
            startPlaying(nextPlayer)
        } catch {
            guard preparationGeneration.isCurrent(generation) else { return }
            if isReconnecting, Self.isConnectionProblem(error) {
                // The library may only be restarting. The wait ends when it takes too long.
                reconnect(after: second * 3)
                return
            }
            endReconnection()
            errorMessage = message(for: error)
        }
    }

    /// Someone may have watched further on another device since this list was loaded. Starting at the old place would
    /// also save it over the new one.
    private func latestPosition() async -> Int64? {
        guard !isMusic, localVideos?.video(for: item) == nil else { return nil }
        // The place from the list is better than a long wait.
        return await answerSoon { [client, item] in try await client.position(of: item.id) } ?? nil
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

    private func requestPlan(
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        startTimeTicks: Int64?,
        mediaSourceID: String?
    ) async throws -> PlaybackPlan {
        let preferences = preferencesStore.load()
        let local = localVideos?.video(for: item)
        isLocal = local != nil
        if let local {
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
        let latestPosition = startTimeTicks == nil ? await latestPosition() : nil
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
            convertsVideo: convertsVideo
        )
    }

    var maxBitrate: Int {
        videoQuality.maxBitrate(isDataLimited: NetworkConditions.shared.isDataLimited)
    }

    private func prepareSample(from samples: any SampleContent, startTimeTicks: Int64?, audioIndex: Int?, subtitleIndex: Int?) {
        let plan = samples.playbackPlan(
            for: item,
            startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0,
            audioStreamIndex: audioIndex,
            subtitleStreamIndex: subtitleIndex
        )
        let nextPlayer = AVPlayer(playerItem: samples.playerItem(for: item))
        player = nextPlayer
        playbackPlan = plan
        selectedAudioIndex = plan.selectedAudioIndex
        selectedSubtitleIndex = plan.selectedSubtitleIndex
        nextPlayer.defaultRate = playbackSpeed
        currentPlaybackSeconds = Double(plan.startTimeTicks) / 10_000_000
        // Sample videos have no media, so they wait for the viewer instead of pretending to play.
        isPlaying = isMusic
        canFindSubtitles = !isMusic
        if !isMusic {
            loadPlaybackContext(for: item.id)
        }
        startRemoteControls(for: nextPlayer)
        loadNextEpisode(for: plan.itemID)
    }

    private func startPlaying(_ player: AVPlayer) {
        if pausesWhenReady {
            isPlaying = false
            pausesWhenReady = false
            isReconnecting = false
            observePlaybackStatus(player)
        } else {
            player.play()
            observePlaybackStatus(player)
            player.rate = playbackSpeed
            isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        }
    }

    private func startRemoteControls(for player: AVPlayer) {
        remoteControls.start(
            player: player,
            item: item,
            client: client,
            previousTrack: previousTrackAction,
            nextTrack: nextTrackAction
        )
    }

    /// The player starts loading right away. Nothing here waits, because every wait delays the picture.
    private func makePlayer(for plan: PlaybackPlan) -> AVPlayer {
        let holdsOpening = plan.resumesMP4Stream && !isMusic && !usesServerSubtitlePlaylists
        let appPlaylist = plan.needsSubtitleCorrection || holdsOpening ? SubtitlePlaylist.appURL(for: plan.url) : nil
        var options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": client.mediaRequestHeaders]
        if appPlaylist != nil {
            options[AVURLAssetHTTPUserAgentKey] = SubtitlePlaylistLoader.userAgent
        }
        let asset = AVURLAsset(url: appPlaylist ?? plan.url, options: options)
        if appPlaylist != nil {
            // The asset doesn't keep its delegate.
            subtitlePlaylistLoader = SubtitlePlaylistLoader(
                headers: client.mediaRequestHeaders,
                delay: subtitleDelay,
                resumeSeconds: holdsOpening ? Double(plan.startTimeTicks) / 10_000_000 : 0
            )
            asset.resourceLoader.setDelegate(subtitlePlaylistLoader, queue: SubtitlePlaylistLoader.queue)
        }
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.textStyleRules = subtitleStyleRules
        let player = AVPlayer(playerItem: playerItem)
        player.defaultRate = playbackSpeed
        if !isMusic {
            // The viewer's choices in this app decide the tracks, not the device language.
            player.appliesMediaSelectionCriteriaAutomatically = false
            let showsOwnSubtitles = isLocal
            Task { await selectSubtitles(for: plan, in: asset, playerItem: playerItem, areShownByApp: showsOwnSubtitles) }
        }
        if plan.startTimeTicks > 0 {
            move(player, to: Double(plan.startTimeTicks) / 10_000_000)
        }
        return player
    }

    var isConverted: Bool { convertsVideo || playbackPlan?.isConverted == true }

    private func loadPlaybackContext(for itemID: String) {
        if contextItemID != itemID {
            // The previous episode's chapters and pictures don't belong to this one.
            contextItemID = itemID
            playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
            previews.begin(itemID: itemID)
        }
        if let samples = AppState.samples {
            playbackContext = samples.playbackContext
            return
        }
        if let local = localVideos?.video(for: item) {
            playbackContext = local.context
            return
        }
        Task {
            guard let context = try? await client.playbackContext(for: itemID), item.id == itemID else { return }
            playbackContext = context
        }
    }

    private func stopPlayer() {
        remoteControls.stop()
        observers.stop()
        audioSession.stopWatching()
        drawnSubtitles.stop()
        pausedAt = nil
        secondsWithoutPicture = 0
        shownSubtitles = nil
        subtitlePlaylistLoader?.stop()
        subtitlePlaylistLoader = nil
        isBuffering = false
        let positionTicks = Int64((player.map(viewerPosition) ?? 0) * 10_000_000)
        pendingSeeks = 0
        player?.pause()
        // Throwing away a video that still waits for an answer freezes the app until the answer comes.
        (player?.currentItem?.asset as? AVURLAsset)?.cancelLoading()
        let hasFailed = player?.currentItem?.status == .failed
        // The screen can keep the player for a moment, and the server would convert again for whatever it still asks.
        player?.replaceCurrentItem(with: nil)
        guard let playbackPlan else {
            player = nil
            return
        }
        if AppState.samples == nil {
            let progress = isLocal && !hasFailed ? localVideos?.stopped(itemID: playbackPlan.itemID, at: Double(positionTicks) / 10_000_000) : nil
            stopReport = Task { [client, startReport, weak localVideos] in
                await startReport?.value
                do {
                    try await client.reportPlaybackStopped(
                        playbackPlan,
                        positionTicks: positionTicks,
                        failed: hasFailed
                    )
                    if let progress {
                        localVideos?.serverKnows(progress)
                    }
                } catch {
                    // A download's place is sent later. For other videos, nothing can be done now.
                }
            }
        }
        self.playbackPlan = nil
        self.player = nil
    }
}
