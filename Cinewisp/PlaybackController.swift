@preconcurrency import AVFoundation
import CoreMedia
import Observation
import UIKit

/// Plays a video, or a queue of songs, and keeps the server up to date. Screens only show its state.
@MainActor
@Observable
final class PlaybackController {
    /// How many episodes start by themselves before asking whether anyone is still watching.
    static let unattendedEpisodeLimit = 3

    private(set) var player: AVPlayer?
    private(set) var playbackPlan: PlaybackPlan?
    private(set) var errorMessage: String?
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
    private(set) var previewImage: UIImage?
    private(set) var isBuffering = false {
        didSet {
            if isBuffering != oldValue {
                watchForStall()
            }
        }
    }
    private var stallCheck: Task<Void, Never>?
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
    private var isPreparing = false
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
    private var previewSheet: (index: Int, picture: CGImage)?
    private var previewPosition: TrickplayTilePosition?
    private var loadingSheetIndex: Int?
    private var contextItemID: String?
    /// While the player moves, it still reports where it was.
    private var pendingSeeks = 0
    private var progressObserver: Any?
    private var positionObserver: Any?
    private var endObserver: (any NSObjectProtocol)?
    private var shownSubtitles: (group: AVMediaSelectionGroup, option: AVMediaSelectionOption)?
    private var itemStatusObserver: NSKeyValueObservation?
    private var playerStatusObserver: NSKeyValueObservation?
    private var screenObserver: NSKeyValueObservation?
    private var subtitlePlaylistLoader: SubtitlePlaylistLoader?
    /// Whether subtitles must work without `SubtitlePlaylist`, because of AirPlay or an earlier problem.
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
    /// How long to wait for a video that isn't arriving before offering Try Again.
    private let patience: Duration
    private let subtitleCheckPause: Duration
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
        patience: Duration = .seconds(45),
        subtitleCheckPause: Duration = .seconds(1),
        findClient: @escaping @MainActor () async -> JellyfinClient? = { nil },
        presentableMessage: @escaping @MainActor (Error) -> String?
    ) {
        self.client = client
        self.preferencesStore = preferencesStore
        self.copyStore = copyStore
        self.localVideos = localVideos
        self.presentableMessage = presentableMessage
        self.minute = minute
        self.patience = patience
        self.subtitleCheckPause = subtitleCheckPause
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
        pausesWhenReady = isPreparing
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
        videoQuality = preferences.videoQuality
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            startTimeTicks: startingFromCurrentItem
                ? item.userData?.playbackPositionTicks
                : retryPositionTicks,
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
        pausesWhenReady = false
        finishedItemID = nil
        lastItemBeforeSleepID = nil
        retryPositionTicks = startTimeTicks
        retryMediaSourceID = mediaSourceID
        let isRetry = errorMessage != nil
        errorMessage = nil
        if isRetry, let found = await findClient() {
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
            errorMessage = message(for: error)
        }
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
        return try await client.playbackPlan(
            for: item,
            startTimeTicks: startTimeTicks,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            mediaSourceID: mediaSourceID,
            preferredCopyID: copyStore.copyID(for: item.id, userID: client.session.userID),
            languages: isMusic ? PlaybackLanguages() : preferences.languages,
            maxBitrate: preferences.videoQuality.maxBitrate(
                isDataLimited: NetworkConditions.shared.isDataLimited
            ),
            usesServerSubtitlePlaylists: usesServerSubtitlePlaylists
        )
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
            observePlaybackStatus(player)
        } else {
            player.play()
            observePlaybackStatus(player)
            player.rate = playbackSpeed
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
        let appPlaylist = plan.needsSubtitleCorrection ? SubtitlePlaylist.appURL(for: plan.url) : nil
        let asset = AVURLAsset(
            url: appPlaylist ?? plan.url,
            options: [
                "AVURLAssetHTTPHeaderFieldsKey": client.mediaRequestHeaders
            ]
        )
        if appPlaylist != nil {
            // The asset doesn't keep its delegate.
            subtitlePlaylistLoader = SubtitlePlaylistLoader(headers: client.mediaRequestHeaders, delay: subtitleDelay)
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

    /// The system can wait forever for a video that stopped arriving, so this ends the wait.
    private func watchForStall() {
        stallCheck?.cancel()
        stallCheck = nil
        guard isBuffering else { return }
        stallCheck = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled else { return }
            self?.handlePlaybackFailure(PlaybackProblem.tooSlow)
        }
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
            previewImage = nil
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

    private func handlePlaybackFailure(_ error: Error?) {
        Diagnostics.record("Playback", in: .playback, error: error)
        player?.pause()
        isBuffering = false
        retryPositionTicks = Int64(currentPlaybackSeconds * 10_000_000)
        retryMediaSourceID = playbackPlan?.mediaSourceID
        // Trying the same thing again may fail again.
        usesServerSubtitlePlaylists = usesServerSubtitlePlaylists || playbackPlan?.needsSubtitleCorrection == true
        errorMessage = error.map(Self.message) ?? "Playback was interrupted. Try again."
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
              let plan = playbackPlan,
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
        // Dragging asks many times a second, but each sheet is needed only once.
        guard loadingSheetIndex != position.tileIndex else { return }
        loadingSheetIndex = position.tileIndex
        let data = try? await client.trickplayTile(
            itemID: plan.itemID,
            tileIndex: position.tileIndex,
            width: trickplay.width,
            mediaSourceID: plan.mediaSourceID
        )
        if loadingSheetIndex == position.tileIndex {
            loadingSheetIndex = nil
        }
        // The viewer may have moved on to another part, or another episode.
        guard plan.itemID == item.id, previewPosition?.tileIndex == position.tileIndex,
              let picture = data.flatMap(UIImage.init(data:))?.cgImage else {
            return
        }
        previewSheet = (position.tileIndex, picture)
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
        previewImage = previewSheet.picture.cropping(to: area).map { UIImage(cgImage: $0) }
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
        switch subtitleAppearance {
        case .standard:
            return nil
        case .large:
            return [
                AVTextStyleRule(textMarkupAttributes: [
                    kCMTextMarkupAttribute_BaseFontSizePercentageRelativeToVideoHeight as String: 6
                ])
            ]
            .compactMap { $0 }
        case .highContrast:
            return [
                AVTextStyleRule(textMarkupAttributes: [
                    kCMTextMarkupAttribute_BaseFontSizePercentageRelativeToVideoHeight as String: 6.5,
                    kCMTextMarkupAttribute_ForegroundColorARGB as String: 0xFFFF_FFFF,
                    kCMTextMarkupAttribute_BackgroundColorARGB as String: 0xD000_0000
                ])
            ]
            .compactMap { $0 }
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
        if AppState.samples == nil {
            await startReport?.value
            try? await client.reportPlaybackStopped(plan, positionTicks: currentTicks)
        }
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
        ) { [weak self] time in
            Task { @MainActor in
                guard let self, player === self.player else { return }
                self.remoteControls.update(player: player)
                self.reportProgress(of: player, at: time.seconds, plan: plan)
            }
        }
        positionObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 1),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                await self?.updatePosition(seconds: time.seconds, player: player)
            }
        }
    }

    private func reportProgress(of player: AVPlayer, at seconds: Double, plan: PlaybackPlan) {
        // While moving, the player still says where it was.
        guard pendingSeeks == 0 else { return }
        let isPaused = player.timeControlStatus == .paused
        Task { [client, startReport] in
            await startReport?.value
            try? await client.reportPlaybackProgress(plan, positionTicks: Int64(seconds * 10_000_000), isPaused: isPaused)
        }
    }

    private func updatePosition(seconds: Double, player: AVPlayer) async {
        guard player === self.player else { return }
        keepSubtitlesOn()
        if pendingSeeks == 0 {
            currentPlaybackSeconds = max(seconds, 0)
        }
        if player.timeControlStatus == .playing {
            // The viewer went back with the system's controls.
            finishedItemID = nil
            lastItemBeforeSleepID = nil
        }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if !isMusic, sleepTimer != .endOfItem, lastItemBeforeSleepID == nil,
           let duration = player.currentItem?.duration.seconds,
           duration.isFinite,
           seconds >= max(0, duration - 0.25) {
            await advancePlaylistIfNeeded()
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
        await prepare(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    private func observePlaybackStatus(_ player: AVPlayer) {
        itemStatusObserver?.invalidate()
        playerStatusObserver?.invalidate()
        screenObserver?.invalidate()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player === player else { return }
                await self.playbackEnded()
            }
        }
        playerStatusObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, observed === self.player else { return }
                self.isPlaying = observed.timeControlStatus != .paused
                if observed.timeControlStatus == .paused, observed.currentItem?.status != .failed,
                   self.finishedItemID == nil, !self.isNearEnd {
                    // Someone paused with the system's own controls. A video that fails stops by itself.
                    self.unattendedEpisodes = 0
                }
                self.isBuffering = observed.timeControlStatus == .waitingToPlayAtSpecifiedRate
                self.keepSubtitlesOn()
            }
        }
        screenObserver = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] observed, _ in
            let isOnAnotherScreen = observed.isExternalPlaybackActive
            Task { @MainActor in
                guard let self, observed === self.player else { return }
                await self.movedToAnotherScreen(isOnAnotherScreen)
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

    /// AirPlay sends the other screen straight to the server, so it can't use playlists that this app corrected.
    private func movedToAnotherScreen(_ isOnAnotherScreen: Bool) async {
        usesServerSubtitlePlaylists = isOnAnotherScreen
        if isOnAnotherScreen, playbackPlan?.needsSubtitleCorrection == true {
            await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
        }
    }

    private var isNearEnd: Bool {
        duration > 0 && currentPlaybackSeconds >= duration - 2
    }

    private func playbackEnded() async {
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
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        shownSubtitles = nil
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
        guard let playbackPlan else {
            player = nil
            return
        }
        let hasFailed = player?.currentItem?.status == .failed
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

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playback,
            mode: isMusic ? .default : .moviePlayback,
            options: []
        )
        try session.setActive(true)
    }
}

enum PlaybackProblem: LocalizedError {
    case tooSlow
    case subtitlesNotReady

    var errorDescription: String? {
        switch self {
        case .tooSlow:
            "This is taking too long. Check that your library is turned on and connected, then try again."
        case .subtitlesNotReady:
            "Your library is still getting these subtitles ready. Look for them in the Subtitles menu in a minute."
        }
    }
}
