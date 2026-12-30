@preconcurrency import AVFoundation
import CinewispCore
import CoreMedia
import Observation

/// Plays a video, or a queue of songs, and keeps the server up to date. Screens only show its state.
@MainActor
@Observable
final class PlaybackController {
    /// How many episodes start by themselves before asking whether anyone is still watching.
    static let unattendedEpisodeLimit = 3

    private(set) var player: AVPlayer?
    private(set) var playbackPlan: PlaybackPlan?
    private(set) var errorMessage: String? {
        didSet { watchWaiting() }
    }
    /// What went wrong, when it's one of the things that a different choice may solve.
    private(set) var problem: PlaybackProblem?
    private(set) var selectedAudioIndex: Int?
    private(set) var selectedSubtitleIndex: Int?
    private(set) var playbackSpeed: Float = 1
    private(set) var subtitleAppearance: SubtitleAppearance = .standard
    /// How many seconds later to show the subtitles, or earlier if it's negative.
    private(set) var subtitleDelay = 0.0
    private(set) var canFindSubtitles = false
    var isFindingSubtitles = false
    private(set) var videoQuality: VideoQuality = .automatic
    private(set) var playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
    private(set) var currentPlaybackSeconds: Double = 0
    private(set) var previewImage: PlatformImage?
    private(set) var isBuffering = false {
        didSet { watchWaiting() }
    }
    /// Explains every wait, and notices the ones that won't end by themselves.
    let waiting: PlaybackWaitMonitor
    /// Whether the video broke off and is opening again by itself.
    private(set) var isReconnecting = false {
        didSet { watchWaiting() }
    }
    private var reconnection: Task<Void, Never>?
    /// How often the video opened again by itself without getting much further.
    private var reconnections = 0
    private var brokeOffSeconds = 0.0
    private var searchesForServer = false
    /// Whether the library makes a new picture and sound, because the original didn't play.
    private var convertsVideo = false
    private var isQualityLowered = false
    /// Whether any of this video was shown.
    private(set) var hasPlayed = false
    private var pausedAt: ContinuousClock.Instant?
    private var resumesAfterInterruption = false
    private var audioObservers: [any NSObjectProtocol] = []
    /// Whether the picture is visible somewhere. Only the screen that shows the video knows.
    var hasPicture: (@MainActor () -> Bool)?
    private var secondsWithoutPicture = 0
    private(set) var nextEpisode: JellyfinItem?
    private var queue: PlaybackQueue
    private(set) var isAdvancingPlaylist = false
    private(set) var isPlaying = true
    /// The video that just played to its end, until the viewer goes back or cancels the countdown.
    private var finishedItemID: String?
    private(set) var sleepTimer = SleepTimer.off
    private var sleepTask: Task<Void, Never>?
    /// The item that ended with the sleep timer. Nothing follows it until the viewer chooses something.
    private var lastItemBeforeSleepID: String?
    /// Whether the sleep timer ran out while the next item was still being prepared.
    private var pausesWhenReady = false
    private var isPreparing = false {
        didSet { watchWaiting() }
    }
    /// Episodes that started by themselves since the viewer last did something.
    private var unattendedEpisodes = 0
    /// Finishes once the server knows that playback started. Every later report waits for it.
    private var startReport: Task<Void, Never>?
    /// Finishes once the server knows where playback stopped.
    private(set) var stopReport: Task<Void, Never>?
    /// Where Try Again should begin, or `nil` to use the item's saved position.
    private var retryPositionTicks: Int64?
    private var retryMediaSourceID: String?
    private var hasSimulatedFailure = false
    /// The picture the server made of many moments, and which moment to show from it.
    private static let secondsBeforePreviews = 15.0
    private static let nearbySheets = 3
    private var previewSheet: (index: Int, picture: CGImage)?
    private var previewPosition: TrickplayTilePosition?
    /// Sheets of small pictures that already arrived, by number.
    private var previewSheets: [Int: Data] = [:]
    private var requestedSheets: Set<Int> = []
    private var loadingSheets: Set<Int> = []
    private var contextItemID: String?
    /// While the player moves, it still reports where it was.
    private var pendingSeeks = 0
    private var progressObserver: Any?
    private var positionObserver: Any?
    private var endObservers: [any NSObjectProtocol] = []
    private var shownSubtitles: (group: AVMediaSelectionGroup, option: AVMediaSelectionOption)?
    private var itemStatusObserver: NSKeyValueObservation?
    private var playerStatusObserver: NSKeyValueObservation?
    private var screenObserver: NSKeyValueObservation?
    private var subtitlePlaylistLoader: SubtitlePlaylistLoader?
    /// Whether a TV shows the video over AirPlay, so this device is free for something else.
    private(set) var isOnTelevision = AppState.samples?.televisionName != nil
    /// What the TV is called, as in the list of AirPlay devices.
    private(set) var televisionName = AppState.samples?.televisionName
    /// Whether the video must play without `SubtitlePlaylist`, because of AirPlay or an earlier problem.
    private var usesServerSubtitlePlaylists = false
    private var preparationGeneration = PlaybackPreparationGeneration()
    private let remoteControls = PlaybackRemoteControls()
    private let preferencesStore: PlaybackPreferencesStore
    private let copyStore: VideoCopyStore
    private weak var localVideos: (any LocalVideos)?
    /// Whether the video plays from this device.
    private(set) var isLocal = false
    /// What people say in a downloaded video. The system shows the subtitles of all others.
    private(set) var subtitleText: String?
    private var subtitleCues: SubtitleCues?
    private var subtitleObserver: Any?
    private let presentableMessage: @MainActor (Error) -> String?
    /// Tests use a shorter one.
    private let minute: Duration
    private let second: Duration
    private let subtitleCheckPause: Duration
    /// What the device is set to, such as "pt-BR".
    private let deviceLanguages: [String]
    /// Asked once, because hardly anyone changes this while watching.
    private var accountLanguages: AccountLanguages?
    /// Where the system announces phone calls and the like.
    private let audioEvents: NotificationCenter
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
        self.audioEvents = audioEvents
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

    /// Ends playback for good. A video that's still being prepared won't start afterwards.
    func stop() {
        _ = preparationGeneration.begin()
        endReconnection()
        isPreparing = false
        setSleepTimer(.off)
        stopPlayer()
    }

    func cancelAutoplay() {
        finishedItemID = nil
        unattendedEpisodes = 0
    }

    // MARK: Sleep timer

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

    // MARK: Preparing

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

    private func preparePlayback(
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
            try configureAudioSession()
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
            installProgressObserver(on: nextPlayer)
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

    private var maxBitrate: Int {
        videoQuality.maxBitrate(isDataLimited: NetworkConditions.shared.isDataLimited)
    }

    /// What to tell the viewer, or `nil` when the app already asks them to sign in again.
    func message(for error: Error) -> String? {
        error is PlaybackProblem ? Self.message(for: error) : presentableMessage(error)
    }

    private static func message(for error: Error) -> String {
        (error as? PlaybackProblem)?.errorDescription ?? UserFacingError.message(for: error)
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

    private var previousTrackAction: (@MainActor () -> Void)? {
        guard canPlayPrevious else { return nil }
        return { [weak self] in
            Task { await self?.playPrevious() }
        }
    }

    private var nextTrackAction: (@MainActor () -> Void)? {
        guard canPlayNext else { return nil }
        return { [weak self] in
            Task { await self?.playNext() }
        }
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

    // MARK: Waiting

    /// The system can wait forever for a video that stopped arriving, and never says why.
    private func watchWaiting() {
        guard errorMessage == nil, isPreparing || isBuffering || isReconnecting else {
            waiting.end()
            return
        }
        waiting.begin { [weak self] in
            self?.waitConditions ?? PlaybackWaitMonitor.Conditions()
        } isLibraryAnswering: { [weak self] in
            await self?.isLibraryAnswering() ?? true
        } onTrouble: { [weak self] trouble in
            self?.handle(trouble)
        }
    }

    private var waitConditions: PlaybackWaitMonitor.Conditions {
        let playerItem = player?.currentItem
        return PlaybackWaitMonitor.Conditions(
            hasPlayed: hasPlayed && !isReconnecting,
            isConverting: isConverted,
            isReconnecting: isReconnecting && !convertsVideo,
            // Asking again while the library prepares the beginning would make it start over.
            canOpenAgain: player != nil && !isLocal && (hasPlayed || playbackPlan?.playMethod == "DirectPlay"),
            received: playerItem?.loadedTimeRanges.reduce(0) { $0 + $1.timeRangeValue.duration.seconds } ?? 0,
            ready: secondsReady,
            refusals: playerItem?.errorLog()?.events.count { Self.isRefusal($0) } ?? 0
        )
    }

    private var secondsReady: Double {
        // A paused video isn't held back by the system.
        guard let player, isBuffering else { return 0 }
        return secondsAhead(in: player)
    }

    /// How much of the video already arrived, from this moment on.
    private func secondsAhead(in player: AVPlayer) -> Double {
        guard let ranges = player.currentItem?.loadedTimeRanges else { return 0 }
        let now = player.currentTime()
        return ranges.map(\.timeRangeValue).first { $0.containsTime(now) }.map { ($0.end - now).seconds } ?? 0
    }

    /// The system also logs every part that isn't ready within a few seconds, which is normal during a conversion.
    private static func isRefusal(_ event: AVPlayerItemErrorLogEvent) -> Bool {
        // Not allowed, not found, and a mistake in the library.
        event.errorDomain == "CoreMediaErrorDomain" && [-12_660, -12_938, -16_847].contains(event.errorStatusCode)
    }

    /// Whether the library says that the next part of the video doesn't exist, instead of having trouble making it.
    private var isPartNotFound: Bool {
        guard let event = player?.currentItem?.errorLog()?.events.last(where: Self.isRefusal) else { return false }
        return event.errorStatusCode == -12_938
    }

    /// What to tell the viewer about the current wait.
    var shownWait: PlaybackWait? { waiting.wait ?? AppState.samples?.playbackWait }

    private var isConverted: Bool { convertsVideo || playbackPlan?.isConverted == true }

    private func isLibraryAnswering() async -> Bool {
        guard !isLocal, AppState.samples == nil else { return true }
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

    private func handle(_ trouble: PlaybackWaitMonitor.Trouble) {
        switch trouble {
        case .heldBack:
            player?.playImmediately(atRate: playbackSpeed)
        case .refused:
            handlePlaybackFailure(isConverted ? PlaybackProblem.conversionFailed : .fileUnavailable)
        case .stuck:
            guard reconnections < 2 else { return }
            reconnections += 1
            if !isMusic, reconnections == 2, waiting.wait != .unreachable {
                convertsVideo = true
            }
            searchesForServer = true
            reconnect()
        case .tooSlow:
            showFailure(isConverted && waiting.wait != .unreachable ? PlaybackProblem.conversionTooSlow : .tooSlow)
        }
    }

    // MARK: Problems

    private static func isConnectionProblem(_ error: Error) -> Bool {
        switch error as? JellyfinClientError {
        case .transport, .notConnected: true
        default: false
        }
    }

    /// Opens the video again where it broke off, and only bothers the viewer when that doesn't help.
    func handlePlaybackFailure(_ error: Error?) {
        // Nobody misses anything once the video is over.
        guard finishedItemID != item.id else { return }
        Diagnostics.record("Playback", in: .playback, error: error)
        var problem = error as? PlaybackProblem
            ?? error.flatMap { PlaybackProblem(systemError: $0, isConverted: isConverted) }
        // The system may call the same gap an early end or a failure. Either way, skipping ahead helps.
        if problem == .conversionFailed, hasPlayed, isPartNotFound {
            problem = .partMissing
        }
        if problem == .otherScreen, subtitlePlaylistLoader != nil {
            // The system may refuse playlists that this app corrected before it says that the video moved.
            if !usesServerSubtitlePlaylists {
                Task { await movedToAnotherScreen(true) }
            }
            return
        }
        // Converting the same thing again rarely helps, but a lost connection may take more than one try.
        let limit = problem != nil && isConverted ? 1 : 2
        guard AppState.samples == nil, !isLocal, problem != .otherScreen, reconnections < limit else {
            showFailure(problem ?? error)
            return
        }
        reconnections += 1
        if !isMusic, problem != nil || reconnections == limit {
            // The file itself may be the problem, or how the app corrects its subtitles.
            convertsVideo = true
            usesServerSubtitlePlaylists = usesServerSubtitlePlaylists || subtitlePlaylistLoader != nil
        }
        searchesForServer = problem == nil
        reconnect(after: reconnections == 1 ? .zero : second * 2)
    }

    private func reconnect(after delay: Duration = .zero) {
        brokeOffSeconds = currentPlaybackSeconds
        // Someone who paused doesn't expect the sound to start.
        pausesWhenReady = pausesWhenReady || isPausedByViewer
        isReconnecting = true
        isBuffering = false
        let positionTicks = Int64(currentPlaybackSeconds * 10_000_000)
        let mediaSourceID = playbackPlan?.mediaSourceID ?? retryMediaSourceID
        reconnection?.cancel()
        reconnection = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            await self.preparePlayback(
                audioStreamIndex: self.selectedAudioIndex,
                subtitleStreamIndex: self.selectedSubtitleIndex,
                startTimeTicks: positionTicks,
                mediaSourceID: mediaSourceID
            )
        }
    }

    private func endReconnection() {
        reconnection?.cancel()
        reconnection = nil
        isReconnecting = false
    }

    private func showFailure(_ error: Error?) {
        // An answer that's still on its way must not start the video behind the explanation.
        _ = preparationGeneration.begin()
        endReconnection()
        isPreparing = false
        player?.pause()
        isPlaying = false
        isBuffering = false
        retryPositionTicks = Int64(currentPlaybackSeconds * 10_000_000)
        retryMediaSourceID = playbackPlan?.mediaSourceID ?? retryMediaSourceID
        // Trying the same thing again may fail again.
        usesServerSubtitlePlaylists = usesServerSubtitlePlaylists || subtitlePlaylistLoader != nil
        problem = isLocal ? .brokenDownload : error as? PlaybackProblem
        errorMessage = (problem ?? error).map(Self.message) ?? "Playback was interrupted. Try again."
    }

    var errorTitle: String {
        let subject = isMusic ? "This song" : "This video"
        return hasPlayed ? "\(subject) stopped" : "\(subject) couldn't start"
    }

    /// The system pauses a video that breaks off, just before saying so.
    private var isPausedByViewer: Bool {
        pausedAt.map { ContinuousClock.now - $0 > .seconds(1) } ?? false
    }

    private var canLowerQuality: Bool {
        !isMusic && !isLocal && maxBitrate > VideoQuality.saveData.maxBitrate(isDataLimited: true)
    }

    /// Whether to suggest a smaller picture, because the wait or the problem may be due to its size.
    var offersLowerQuality: Bool {
        guard canLowerQuality else { return false }
        if AppState.samples?.playbackWait != nil { return true }
        if errorMessage != nil {
            return problem?.mayPassWithLowerQuality == true
        }
        return waiting.isLong && waiting.wait?.isShorterWithLowerQuality == true
    }

    /// Continues this video with a smaller picture, without changing the viewer's usual choice.
    func lowerQuality() async {
        isQualityLowered = true
        videoQuality = .saveData
        await openAgain(at: currentPlaybackSeconds)
    }

    /// Moves past a part that's damaged.
    func skipAhead() async {
        await openAgain(at: min(currentPlaybackSeconds + 30, max((playbackPlan?.duration ?? duration) - 5, currentPlaybackSeconds)))
    }

    private func openAgain(at seconds: Double) async {
        endReconnection()
        reconnections = 0
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            startTimeTicks: Int64(seconds * 10_000_000),
            mediaSourceID: playbackPlan?.mediaSourceID ?? retryMediaSourceID
        )
    }

    private func selectSubtitles(
        for plan: PlaybackPlan,
        in asset: AVURLAsset,
        playerItem: AVPlayerItem,
        areShownByApp: Bool
    ) async {
        // Playback should continue without subtitles if the list can't be read.
        guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }
        let option = !areShownByApp && (plan.selectedSubtitleIndex ?? -1) >= 0 ? group.defaultOption : nil
        playerItem.select(option, in: group)
        guard let option, playerItem === player?.currentItem else { return }
        shownSubtitles = (group, option)
    }

    /// Apple TV's player often turns subtitles off just after a video is ready, without telling anyone.
    private func keepSubtitlesOn() {
        guard let shownSubtitles, let playerItem = player?.currentItem,
              playerItem.currentMediaSelection.selectedMediaOption(in: shownSubtitles.group) == nil else { return }
        playerItem.select(shownSubtitles.option, in: shownSubtitles.group)
    }

    private func loadPlaybackContext(for itemID: String) {
        if contextItemID != itemID {
            // The previous episode's chapters and pictures don't belong to this one.
            contextItemID = itemID
            playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
            previewSheet = nil
            previewPosition = nil
            previewImage = nil
            previewSheets = [:]
            requestedSheets = []
            loadingSheets = []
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

    private func move(_ player: AVPlayer, to seconds: Double) {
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
        if AppState.samples != nil, let durationTicks = item.runTimeTicks,
           seconds >= Double(durationTicks) / 10_000_000 - 1 {
            // Sample videos have no media, so choosing the last moment finishes them.
            finishedItemID = item.id
        }
        if AppState.samples?.failsPlaybackAfterSeeking == true, !hasSimulatedFailure {
            hasSimulatedFailure = true
            handlePlaybackFailure(JellyfinClientError.transport("Fixture playback failure"))
        }
    }

    func togglePlayback() {
        guard let player else { return }
        unattendedEpisodes = 0
        if isPlaying {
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
        guard let trickplay = playbackContext.trickplay,
              let position = trickplay.tilePosition(for: seconds) else {
            previewImage = nil
            return
        }
        previewPosition = position
        if previewSheet?.index == position.tileIndex {
            showPreview(from: trickplay)
            return
        }
        previewImage = nil
        await loadPreviewSheet(position.tileIndex, of: trickplay)
    }

    /// Loads the small pictures around this moment, once the video itself has plenty ready.
    private func preparePreviews(for player: AVPlayer) {
        guard let trickplay = playbackContext.trickplay, loadingSheets.isEmpty,
              !NetworkConditions.shared.isDataLimited,
              // Near the end, there's less left to wait for.
              secondsAhead(in: player) >= min(Self.secondsBeforePreviews, duration - currentPlaybackSeconds - 1),
              let current = trickplay.tilePosition(for: currentPlaybackSeconds)?.tileIndex else { return }
        let nearby = max(current - Self.nearbySheets, 0)...current + Self.nearbySheets
        previewSheets = previewSheets.filter { nearby.contains($0.key) }
        requestedSheets.formIntersection(nearby)
        let next = nearby.filter { $0 < trickplay.tileCount && previewSheets[$0] == nil && !requestedSheets.contains($0) }
            .min { abs($0 - current) < abs($1 - current) }
        guard let next else { return }
        // A sheet that's missing isn't asked for again until someone wants it.
        requestedSheets.insert(next)
        Task { await loadPreviewSheet(next, of: trickplay) }
    }

    private func loadPreviewSheet(_ index: Int, of trickplay: TrickplaySpec) async {
        // Dragging asks many times a second, but each sheet is needed only once.
        if previewSheets[index] == nil {
            guard let plan = playbackPlan, loadingSheets.insert(index).inserted else { return }
            let data = try? await client.trickplayTile(
                itemID: plan.itemID,
                tileIndex: index,
                width: trickplay.width,
                mediaSourceID: plan.mediaSourceID
            )
            // Another episode may have started.
            guard plan.itemID == item.id else { return }
            loadingSheets.remove(index)
            previewSheets[index] = data
        }
        // The viewer may have moved on to another part, or not be looking for one.
        guard previewPosition?.tileIndex == index, previewSheet?.index != index,
              let picture = previewSheets[index].flatMap(PlatformImage.init(data:))?.cgImage else { return }
        previewSheet = (index, picture)
        showPreview(from: trickplay)
    }

    private func showPreview(from trickplay: TrickplaySpec) {
        guard let previewSheet, let previewPosition else { return }
        let area = CGRect(
            x: previewPosition.column * trickplay.thumbnailWidth,
            y: previewPosition.row * trickplay.thumbnailHeight,
            width: trickplay.thumbnailWidth,
            height: trickplay.thumbnailHeight
        )
        previewImage = previewSheet.picture.cropping(to: area).map { PlatformImage(cgImage: $0) }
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

    func updateVideoQuality(_ quality: VideoQuality) async {
        guard quality != videoQuality else { return }
        isQualityLowered = false
        videoQuality = quality
        preferencesStore.update { $0.videoQuality = quality }
        // Reopens the video at the same moment with the new choice.
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
    }

    func updateSubtitleAppearance(_ appearance: SubtitleAppearance) {
        subtitleAppearance = appearance
        preferencesStore.update { $0.subtitleAppearance = appearance }
        player?.currentItem?.textStyleRules = subtitleStyleRules
    }

    private var subtitleStyleRules: [AVTextStyleRule]? {
        subtitleAppearance.percentOfPicture.map { percent in
            [AVTextStyleRule(textMarkupAttributes: [
                kCMTextMarkupAttribute_BaseFontSizePercentageRelativeToVideoHeight as String: percent
            ])].compactMap { $0 }
        }
    }

    func chooseAudio(_ track: PlaybackTrack) async {
        if let language = track.language {
            preferencesStore.update { $0.languages.audio = language }
        }
        await switchTracks(audioIndex: track.index, subtitleIndex: selectedSubtitleIndex)
    }

    /// - Parameter track: The subtitles to show, or `nil` to turn them off.
    func chooseSubtitles(_ track: PlaybackTrack?) async {
        if track == nil {
            preferencesStore.update { $0.languages.subtitles = .off }
        } else if let language = track?.language {
            preferencesStore.update { $0.languages.subtitles = .language(language) }
        }
        subtitleDelay = 0
        if isLocal, let playbackPlan {
            selectedSubtitleIndex = track?.index ?? -1
            await showLocalSubtitles(for: playbackPlan)
            return
        }
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: track?.index ?? -1)
    }

    var offersSubtitles: Bool {
        canFindSubtitles || playbackPlan?.subtitleTracks.isEmpty == false
    }

    /// Only text can move. Over AirPlay, the other screen gets its subtitles straight from the server.
    var canMoveSubtitles: Bool {
        if isLocal { return subtitleCues != nil }
        guard let plan = playbackPlan, plan.needsSubtitleCorrection else { return false }
        return plan.subtitleTracks.contains { $0.index == selectedSubtitleIndex && $0.isText }
    }

    func updateSubtitleDelay(_ delay: Double) async {
        guard delay != subtitleDelay else { return }
        subtitleDelay = delay
        guard !isLocal else { return }
        // Reopens the video at the same moment, because the player can't move subtitles it already has.
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
    }

    /// Apple's player can't add a subtitle file to a video on this device, so the app draws the words itself.
    private func showLocalSubtitles(for plan: PlaybackPlan) async {
        if let subtitleObserver, let player {
            player.removeTimeObserver(subtitleObserver)
        }
        subtitleObserver = nil
        subtitleText = nil
        subtitleCues = nil
        guard isLocal, let index = selectedSubtitleIndex, index >= 0, let localVideos else { return }
        let cues = await localVideos.subtitles(for: item, index: index)
        guard plan == playbackPlan, index == selectedSubtitleIndex, let player, subtitleObserver == nil else { return }
        subtitleCues = cues
        subtitleObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let text = self.subtitleCues?.text(at: time.seconds - self.subtitleDelay)
                if text != self.subtitleText {
                    self.subtitleText = text
                }
            }
        }
    }

    // MARK: Finding subtitles

    private func checkSubtitlePermission() {
        guard !canFindSubtitles, !isLocal else { return }
        Task {
            canFindSubtitles = (try? await client.canAddSubtitles()) ?? false
        }
    }

    /// The language to look in first, as a three-letter code.
    var preferredSubtitleLanguage: String? {
        guard case .language(let language) = preferencesStore.load().languages.subtitles else { return nil }
        return language
    }

    func findSubtitles(in language: String) async throws -> [SubtitleMatch] {
        if let samples = AppState.samples {
            return samples.subtitleMatches(in: language)
        }
        return try await client.subtitleMatches(for: item.id, language: language)
    }

    /// Adds the subtitles to the library and shows them.
    func addSubtitles(_ match: SubtitleMatch, in language: String) async throws {
        if let samples = AppState.samples {
            await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: samples.addSubtitles(match))
            return
        }
        let itemID = item.id
        let before = try await client.tracks(of: itemID)
        try await client.addSubtitles(match, to: itemID)
        // The server answers before it has looked at the new file.
        for _ in 0..<20 {
            try await Task.sleep(for: subtitleCheckPause)
            let now = try await client.tracks(of: itemID)
            guard let added = now.subtitlesAdded(since: before) else { continue }
            guard item.id == itemID else { return }
            preferencesStore.update { $0.languages.subtitles = .language(added.language ?? language) }
            subtitleDelay = 0
            await switchTracks(
                audioIndex: now.audioIndex(matching: selectedAudioIndex, in: before),
                subtitleIndex: added.index
            )
            return
        }
        throw PlaybackProblem.subtitlesNotReady
    }

    private func switchTracks(audioIndex: Int?, subtitleIndex: Int?) async {
        guard let plan = playbackPlan, let player else { return }
        unattendedEpisodes = 0
        let currentTicks = Int64(viewerPosition(in: player) * 10_000_000)
        let generation = preparationGeneration.current
        if AppState.samples == nil {
            await startReport?.value
            try? await client.reportPlaybackStopped(plan, positionTicks: currentTicks)
        }
        // The viewer may have closed the video, or moved on to another one, before the server answered.
        guard preparationGeneration.isCurrent(generation) else { return }
        selectedAudioIndex = audioIndex
        selectedSubtitleIndex = subtitleIndex
        playbackPlan = nil
        await preparePlayback(
            audioStreamIndex: audioIndex,
            subtitleStreamIndex: subtitleIndex,
            startTimeTicks: currentTicks,
            mediaSourceID: plan.mediaSourceID
        )
    }

    private func installProgressObserver(on player: AVPlayer) {
        guard let plan = playbackPlan else { return }
        progressObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 10, preferredTimescale: 1),
            queue: .main
        ) { [weak self, weak player] time in
            Task { @MainActor in
                guard let self, let player, player === self.player else { return }
                self.remoteControls.update(player: player)
                self.reportProgress(of: player, at: time.seconds, plan: plan)
            }
        }
        positionObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 1),
            queue: .main
        ) { [weak self, weak player] time in
            Task { @MainActor in
                guard let player else { return }
                await self?.updatePosition(seconds: time.seconds, player: player)
            }
        }
    }

    private func reportProgress(of player: AVPlayer, at seconds: Double, plan: PlaybackPlan) {
        // While moving, the player still says where it was.
        guard pendingSeeks == 0 else { return }
        let isPaused = player.timeControlStatus == .paused
        let progress = saveLocalPlace(at: seconds)
        Task { [client, startReport, weak localVideos] in
            await startReport?.value
            do {
                try await client.reportPlaybackProgress(plan, positionTicks: Int64(seconds * 10_000_000), isPaused: isPaused)
                // The server only marks a video as watched once it stops.
                if let progress, !progress.isPlayed {
                    localVideos?.serverKnows(progress)
                }
            } catch {
                // A download's place is sent later. Another video reports again in a moment.
            }
        }
    }

    /// The system can end the app at any time, and nobody but this device may know where a download was.
    @discardableResult
    private func saveLocalPlace(at seconds: Double) -> OfflineProgress? {
        guard isLocal, hasPlayed, let playbackPlan else { return nil }
        return localVideos?.stopped(itemID: playbackPlan.itemID, at: seconds)
    }

    private func updatePosition(seconds: Double, player: AVPlayer) async {
        guard player === self.player else { return }
        keepSubtitlesOn()
        if pendingSeeks == 0 {
            currentPlaybackSeconds = max(seconds, 0)
        }
        if player.timeControlStatus == .playing {
            hasPlayed = true
            if currentPlaybackSeconds > brokeOffSeconds + 10 {
                reconnections = 0
            }
            noteTelevision(for: player)
            checkPicture(of: player)
#if !os(tvOS)
            // Apple TV's player finds its own.
            preparePreviews(for: player)
#endif
            // The viewer went back with the system's controls.
            finishedItemID = nil
            lastItemBeforeSleepID = nil
        }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if !isMusic, sleepTimer != .endOfItem, lastItemBeforeSleepID == nil,
           let duration = player.currentItem?.duration.seconds,
           duration.isFinite,
           seconds >= max(0, duration - 0.25), !endedTooEarly {
            await advancePlaylistIfNeeded()
        }
    }

    /// Apple's player can play the sound of a video without its picture, and doesn't call that a problem.
    private func checkPicture(of player: AVPlayer) {
        guard let hasPicture, !isMusic, !isLocal, let playbackPlan, !playbackPlan.isConverted, !convertsVideo,
              !hasPicture(), AppActivity.isInFront else {
            secondsWithoutPicture = 0
            return
        }
        secondsWithoutPicture += 1
        if secondsWithoutPicture >= 5 {
            secondsWithoutPicture = 0
            handlePlaybackFailure(PlaybackProblem.unreadable)
        }
    }

    // MARK: Queue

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

    private func observePlaybackStatus(_ player: AVPlayer) {
        itemStatusObserver?.invalidate()
        playerStatusObserver?.invalidate()
        screenObserver?.invalidate()
        endObservers = [
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak self, weak player] _ in
                Task { @MainActor in
                    guard let self, let player, self.player === player else { return }
                    await self.playbackEnded()
                }
            },
            // Without this, a video that breaks off only looks paused.
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak self, weak player] notification in
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                Task { @MainActor in
                    guard let self, let player, self.player === player else { return }
                    self.handlePlaybackFailure(error)
                }
            }
        ]
        observeAudio()
        playerStatusObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, observed === self.player else { return }
                self.isPlaying = observed.timeControlStatus != .paused
                self.pausedAt = self.isPlaying ? nil : self.pausedAt ?? .now
                if observed.timeControlStatus == .playing {
                    self.isReconnecting = false
                }
                if observed.timeControlStatus == .paused, observed.currentItem?.status != .failed,
                   self.finishedItemID == nil, !self.isNearEnd {
                    // Someone paused with the system's own controls. A video that fails stops by itself.
                    self.unattendedEpisodes = 0
                    if self.pendingSeeks == 0 {
                        self.saveLocalPlace(at: observed.currentTime().seconds)
                    }
                }
                self.isBuffering = observed.timeControlStatus == .waitingToPlayAtSpecifiedRate
                self.keepSubtitlesOn()
            }
        }
        screenObserver = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, observed === self.player else { return }
                // Changes may arrive out of order, so only the current state counts.
                self.noteTelevision(for: observed)
                await self.movedToAnotherScreen(observed.isExternalPlaybackActive)
            }
        }
        itemStatusObserver = player.currentItem?.observe(\.status, options: [.initial, .new]) { [weak self, weak player] item, _ in
            if item.status == .failed {
                let error = item.error
                Task { @MainActor in
                    guard let self, let player, player === self.player else { return }
                    self.handlePlaybackFailure(error)
                }
            }
        }
    }

    /// Another video needs a moment to reach the TV, so only a player that's already playing can say that it's not there.
    private func noteTelevision(for player: AVPlayer) {
        guard AppState.samples == nil, !isMusic else { return }
        let isActive = player.isExternalPlaybackActive
        let name = isActive ? connectedTelevision : nil
        if isActive != isOnTelevision {
            isOnTelevision = isActive
        }
        if name != televisionName {
            televisionName = name
        }
    }

    /// A Mac doesn't say what its TVs are called.
    private var connectedTelevision: String? {
#if os(macOS)
        nil
#else
        AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }?.portName
#endif
    }

    /// AirPlay sends the other screen straight to the server, so it can't use playlists that this app corrected.
    private func movedToAnotherScreen(_ isOnAnotherScreen: Bool) async {
        let isMoving = isOnAnotherScreen && !usesServerSubtitlePlaylists
        usesServerSubtitlePlaylists = isOnAnotherScreen
        if isMoving, subtitlePlaylistLoader != nil {
            await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
        }
    }

    private var isNearEnd: Bool {
        duration > 0 && currentPlaybackSeconds >= duration - 2
    }

    private func playbackEnded() async {
        if endedTooEarly {
            handlePlaybackFailure(PlaybackProblem.partMissing)
            return
        }
        if sleepTimer == .endOfItem {
            sleepTimer = .off
            lastItemBeforeSleepID = item.id
            if isMusic {
                rewindMusic()
            }
        } else if !isMusic {
            finishedItemID = item.id
        } else if repeatMode == .one || (repeatMode == .all && playlist.count == 1) {
            await repeatSong()
        } else if canPlayNext {
            await playNext()
        } else {
            rewindMusic()
        }
    }

    /// The player calls it the end when it can't get the rest of a video, and even shortens its length to match.
    private var endedTooEarly: Bool {
        guard !isMusic, !isLocal, AppState.samples == nil, let player, let length = playbackPlan?.duration else { return false }
        let position = player.currentTime().seconds
        // The stated length is often a little off.
        guard length - position > max(1, min(30, length * 0.05)) else { return false }
        // It ended at the same moment twice, so near the end this is probably really all there is.
        let isRepeated = reconnections > 0 && abs(position - brokeOffSeconds) < 2
        return !(isRepeated && position > length * 0.9)
    }

    // MARK: Interruptions

#if os(macOS)
    /// On a Mac, other apps play beside this one, and nobody has to share.
    private func observeAudio() {}
    private func configureAudioSession() throws {}
#else
    /// Continues after a phone call or another app, as people expect from the system's own apps.
    private func observeAudio() {
        audioObservers = [
            audioEvents.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let type = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionType.init)
                let options = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map(AVAudioSession.InterruptionOptions.init)
                Task { @MainActor in
                    self?.interrupted(type, shouldResume: options?.contains(.shouldResume) == true)
                }
            },
            // The system's media services restarted, which stops every player for good.
            audioEvents.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.player != nil, self.errorMessage == nil, AppState.samples == nil else { return }
                    self.reconnect()
                }
            }
        ]
    }

    private func interrupted(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            resumesAfterInterruption = !isPausedByViewer && finishedItemID == nil && errorMessage == nil
        case .ended:
            guard resumesAfterInterruption, shouldResume, let player, errorMessage == nil else { return }
            resumesAfterInterruption = false
            player.play()
            remoteControls.update(player: player)
        default:
            break
        }
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playback,
            mode: isMusic ? .default : .moviePlayback,
            options: []
        )
        try session.setActive(true)
    }
#endif

    private func repeatSong() async {
        guard let player else { return }
        await player.seek(to: .zero)
        // The song may have been changed or stopped meanwhile.
        guard player === self.player else { return }
        currentPlaybackSeconds = 0
        player.play()
        remoteControls.update(player: player)
    }

    /// Doesn't wait for the player to move, which may never happen if the song became unavailable.
    private func rewindMusic() {
        player?.seek(to: .zero)
        player?.pause()
        isPlaying = false
    }

    private func loadNextEpisode(for itemID: String) {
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

    /// A player that failed, or hasn't reached its starting point yet, can report the beginning, which would erase
    /// the viewer's place.
    private func viewerPosition(in player: AVPlayer) -> Double {
        let isLost = pendingSeeks > 0 || player.currentItem?.status == .failed
        let seconds = isLost ? currentPlaybackSeconds : player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    private func stopPlayer() {
        remoteControls.stop()
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
        playerStatusObserver?.invalidate()
        playerStatusObserver = nil
        screenObserver?.invalidate()
        screenObserver = nil
        endObservers.forEach(NotificationCenter.default.removeObserver)
        audioObservers.forEach(audioEvents.removeObserver)
        endObservers = []
        audioObservers = []
        pausedAt = nil
        secondsWithoutPicture = 0
        shownSubtitles = nil
        subtitlePlaylistLoader?.stop()
        subtitlePlaylistLoader = nil
        isBuffering = false
        let positionTicks = Int64((player.map(viewerPosition) ?? 0) * 10_000_000)
        pendingSeeks = 0
        player?.pause()
        if let progressObserver, let player {
            player.removeTimeObserver(progressObserver)
        }
        if let positionObserver, let player {
            player.removeTimeObserver(positionObserver)
        }
        progressObserver = nil
        positionObserver = nil
        if let subtitleObserver, let player {
            player.removeTimeObserver(subtitleObserver)
        }
        subtitleObserver = nil
        subtitleText = nil
        subtitleCues = nil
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
