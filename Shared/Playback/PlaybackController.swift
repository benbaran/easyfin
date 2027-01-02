@preconcurrency import AVFoundation
import CinewispCore
import CoreMedia
import Observation

/// Plays a video, or a queue of songs, and keeps the server up to date. Screens only show its state.
/// Its work is sorted into the `PlaybackController+…` files, and nothing outside those changes what's stored here.
/// Whatever needs no player is a part of its own: `PlaybackOpener`, `PlaybackRecovery`, `PlaybackReports`, and more below.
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
    var recovery = PlaybackRecovery()
    var isQualityLowered = false
    /// The largest video the library was asked for when this one opened.
    private(set) var openedBitrate = 0
    /// Whether the player was told to use another language than the one it would start with.
    var choseOriginalSound = false
    /// The next episode, opened during the last minute of this one.
    var nextOpening: NextEpisodeOpening?
    /// Whether any of this video was shown.
    var hasPlayed = false
    /// Whether the video opens, for the first time or again, and hasn't started yet.
    var isOpening = false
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
    let sleepClock: SleepClock
    /// Whether the sleep timer ran out while the next item was still being prepared.
    var pausesWhenReady = false
    var isPreparing = false {
        didSet { watchWaiting() }
    }
    /// Episodes that started by themselves since the viewer last did something.
    var unattendedEpisodes = 0
    let reports: PlaybackReports
    let opener: PlaybackOpener
    /// Where Try Again should begin, or `nil` to use the item's saved position.
    var retryPositionTicks: Int64?
    var retryMediaSourceID: String?
    var hasSimulatedFailure = false
    let previews = PlaybackPreviews()
    var lyrics: Lyrics?
    var lyricsItemID: String?
    private var contextItemID: String?
    /// While the player moves, it still reports where it was.
    var pendingSeeks = 0
    let observers = PlayerObservers()
    var shownSubtitles: (group: AVMediaSelectionGroup, option: AVMediaSelectionOption)?
    var subtitlePlaylistLoader: SubtitlePlaylistLoader?
    /// Whether a TV shows the video over AirPlay, so this device is free for something else.
    var isOnTelevision = false
    /// What the TV is called, as in the list of AirPlay devices.
    var televisionName: String?
    /// Takes the place of a real video in Demo Mode and UI tests.
    let simulation: (any Simulation)?
    var preparationGeneration = RequestGeneration()
    let remoteControls = PlaybackRemoteControls()
    let preferencesStore: PlaybackPreferencesStore
    weak var localVideos: (any LocalVideos)?
    /// Whether the video plays from this device.
    private(set) var isLocal = false
    let drawnSubtitles = DrawnSubtitles()
    /// Whether the video plays in a small window over other apps, where only the picture itself shows.
    var isFloating = false {
        didSet {
            guard isFloating != oldValue else { return }
            Task { await showWordsInSmallWindow() }
        }
    }
    /// The latest change to the picture of the small window. Each waits for the one before it.
    var smallWindowChange: Task<Void, Never>?
    /// When the video last went on after such a change, and how fast.
    var smallWindowResume: (time: ContinuousClock.Instant, rate: Float)?
    let handleFailure: @MainActor (Error) -> String?
    /// Tests use a shorter one.
    let minute: Duration
    let second: Duration
    let subtitleCheckPause: Duration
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
        preferencesStore: PlaybackPreferencesStore,
        copyStore: VideoCopyStore,
        localVideos: (any LocalVideos)? = nil,
        simulation: (any Simulation)? = nil,
        minute: Duration = .seconds(60),
        second: Duration = .seconds(1),
        patience: Int = 45,
        isOffline: @escaping @MainActor () -> Bool = { NetworkConditions.shared.isOffline },
        subtitleCheckPause: Duration = .seconds(1),
        deviceLanguages: [String] = Locale.preferredLanguages,
        audioEvents: NotificationCenter = .default,
        findClient: @escaping @MainActor () async -> JellyfinClient? = { nil },
        handleFailure: @escaping @MainActor (Error) -> String?
    ) {
        self.client = client
        self.preferencesStore = preferencesStore
        self.localVideos = localVideos
        self.simulation = simulation
        televisionName = simulation?.televisionName
        isOnTelevision = simulation?.televisionName != nil
        self.handleFailure = handleFailure
        self.minute = minute
        self.second = second
        waiting = PlaybackWaitMonitor(second: second, patience: patience, isOffline: isOffline)
        self.subtitleCheckPause = subtitleCheckPause
        sleepClock = SleepClock(minute: minute)
        reports = PlaybackReports(localVideos: localVideos)
        opener = PlaybackOpener(
            preferencesStore: preferencesStore, copyStore: copyStore, localVideos: localVideos,
            deviceLanguages: deviceLanguages, second: second
        )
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
    var isMusic: Bool { item.isSong }
    var sleepTimer: SleepTimer { sleepClock.timer }
    var previewImage: PlatformImage? { previews.image }
    /// The small window has its own.
    var subtitleText: String? { isFloating ? nil : drawnSubtitles.text }

    /// Ends playback for good. A video that's still being prepared won't start afterwards.
    func stop() {
        _ = preparationGeneration.begin()
        endReconnection()
        isPreparing = false
        setSleepTimer(.off)
        forgetNextEpisode()
        stopPlayer()
    }

    func prepare(startingFromCurrentItem: Bool = false) async {
        let preferences = preferencesStore.load()
        playbackSpeed = preferences.playbackSpeed
        subtitleAppearance = preferences.subtitleAppearance
        videoQuality = isQualityLowered ? .saveData : preferences.videoQuality
        endReconnection()
        recovery.startOver()
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            // The next part follows from its start, even if someone once stopped in it.
            startTimeTicks: startingFromCurrentItem ? item.part.map { _ in 0 } : retryPositionTicks,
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
        // Where the last video stood means nothing for the next one. The library may still know a better place.
        currentPlaybackSeconds = Ticks.seconds(startTimeTicks ?? 0)
        isOpening = true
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
        sleepClock.wakeUp()
        retryPositionTicks = startTimeTicks
        retryMediaSourceID = mediaSourceID
        let wasLost = recovery.takeServerSearch()
        let searchesForServer = errorMessage != nil || wasLost
        errorMessage = nil
        problem = nil
        if searchesForServer, let found = await findClient() {
            guard preparationGeneration.isCurrent(generation) else { return }
            client = found
        }
        do {
            try audioSession.activate(forMusic: isMusic)
            try await findParts(fromBeginning: startTimeTicks == 0)
            isLocal = localVideos?.video(for: item) != nil
            openedBitrate = maxBitrate
            var request = request
            request.audioStreamIndex = audioStreamIndex
            request.subtitleStreamIndex = subtitleStreamIndex
            request.startTimeTicks = startTimeTicks
            request.mediaSourceID = mediaSourceID
            let openedEarly = searchesForServer ? nil : await takeNextEpisode(for: request)
            guard preparationGeneration.isCurrent(generation) else {
                openedEarly.map { opener.discard($0, from: client) }
                return
            }
            if let openedEarly {
                start(openedEarly)
                return
            }
            let plan = try await opener.plan(for: item, request, from: client)
            guard preparationGeneration.isCurrent(generation) else { return }
            if let simulation {
                simulate(plan, with: simulation)
            } else {
                start(open(plan, subtitleDelay: subtitleDelay))
            }
        } catch {
            if preparationGeneration.isCurrent(generation) {
                explainMissingPlan(error)
            }
        }
    }

    var maxBitrate: Int {
        videoQuality.maxBitrate(isDataLimited: NetworkConditions.shared.isDataLimited)
    }

    /// What earlier problems and the connection ask for.
    var request: PlaybackOpener.Request {
        PlaybackOpener.Request(
            maxBitrate: maxBitrate,
            conversion: recovery.conversion,
            usesOriginalTracks: recovery.usesOriginalTracks,
            usesServerSubtitlePlaylists: recovery.usesServerSubtitlePlaylists
        )
    }

    func open(_ plan: PlaybackPlan, subtitleDelay: Double) -> OpenedVideo {
        let video = opener.open(
            plan, isMusic: isMusic, subtitleDelay: subtitleDelay,
            usesServerSubtitlePlaylists: recovery.usesServerSubtitlePlaylists, from: client
        )
        if !isMusic, !plan.isOriginal, let playerItem = video.player.currentItem {
            Task { await selectSubtitles(for: plan, in: playerItem) }
        }
        return video
    }

    private func explainMissingPlan(_ error: Error) {
        if isReconnecting, Self.isConnectionProblem(error) {
            // The library may only be restarting. The wait ends when it takes too long.
            reconnect(after: second * 3)
            return
        }
        endReconnection()
        errorMessage = message(for: error)
    }

    private func start(_ video: OpenedVideo) {
        let plan = video.plan
        let nextPlayer = video.player
        nextPlayer.defaultRate = playbackSpeed
        nextPlayer.currentItem?.textStyleRules = subtitleStyleRules
        subtitlePlaylistLoader = video.playlistLoader
        player = nextPlayer
        playbackPlan = plan
        selectedAudioIndex = plan.selectedAudioIndex
        selectedSubtitleIndex = plan.selectedSubtitleIndex
        currentPlaybackSeconds = Ticks.seconds(plan.startTimeTicks)
        isPlaying = true
        if plan.startTimeTicks > 0, abs(nextPlayer.currentTime().seconds - currentPlaybackSeconds) > 1 {
            move(nextPlayer, to: currentPlaybackSeconds)
        }
        loadExtras()
        startRemoteControls(for: nextPlayer)
        loadNextEpisode(for: plan.itemID)
        watchProgress(of: nextPlayer)
        Task { await startSubtitles(for: plan) }
        Task { await checkSound(of: plan) }
        reports.start(plan, to: client)
        if plan.needsSoundChoice {
            // Nobody should hear another language first.
            isBuffering = true
            Task { await startInChosenLanguage(nextPlayer) }
        } else {
            startPlaying(nextPlayer)
        }
    }

    private func startInChosenLanguage(_ player: AVPlayer) async {
        let isFound = await selectOriginalSound(selectedAudioIndex)
        guard player === self.player else { return }
        if isFound || !recovery.usesOriginalTracks {
            startPlaying(player)
        } else {
            await openAsStream()
        }
    }

    private func simulate(_ plan: PlaybackPlan, with simulation: any Simulation) {
        let nextPlayer = AVPlayer(playerItem: simulation.playerItem(for: item))
        player = nextPlayer
        playbackPlan = plan
        selectedAudioIndex = plan.selectedAudioIndex
        selectedSubtitleIndex = plan.selectedSubtitleIndex
        nextPlayer.defaultRate = playbackSpeed
        currentPlaybackSeconds = Ticks.seconds(plan.startTimeTicks)
        // Sample videos have no media, so they wait for the viewer instead of pretending to play.
        isPlaying = isMusic
        loadExtras()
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

    var isConverted: Bool { recovery.convertsVideo || playbackPlan?.isConverted == true }

    /// What someone can do besides watching or listening.
    private func loadExtras() {
        if isMusic {
            loadLyrics(for: item)
        } else {
            loadPlaybackContext(for: item.id)
            checkSubtitlePermission()
        }
    }

    private func loadPlaybackContext(for itemID: String) {
        if contextItemID != itemID {
            // The previous episode's chapters and pictures don't belong to this one.
            contextItemID = itemID
            playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
            previews.begin(itemID: itemID)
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
        reports.endPause()
        pausedAt = nil
        secondsWithoutPicture = 0
        shownSubtitles = nil
        smallWindowResume = nil
        choseOriginalSound = false
        subtitlePlaylistLoader?.stop()
        subtitlePlaylistLoader = nil
        isBuffering = false
        let positionTicks = Ticks.count(in: player.map(viewerPosition) ?? 0)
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
        let saved = isLocal && !hasFailed ? localVideos?.stopped(itemID: playbackPlan.itemID, at: Ticks.seconds(positionTicks)) : nil
        reports.stop(playbackPlan, at: positionTicks, hasFailed: hasFailed, saved: saved, to: client)
        if let part = playlist.first(where: { $0.id == playbackPlan.itemID && $0.part != nil }) {
            reports.settle(part, at: positionTicks, to: client)
        }
        self.playbackPlan = nil
        self.player = nil
    }
}
