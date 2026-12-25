@preconcurrency import AVFoundation
import CoreMedia
import Observation
import UIKit

/// Plays a video, or a queue of songs, and keeps the server up to date. Screens only show its state.
@MainActor
@Observable
final class PlaybackController {
    private(set) var player: AVPlayer?
    private(set) var playbackPlan: PlaybackPlan?
    private(set) var errorMessage: String?
    private(set) var selectedAudioIndex: Int?
    private(set) var selectedSubtitleIndex: Int?
    private(set) var playbackSpeed: Float = 1
    private(set) var subtitleAppearance: SubtitleAppearance = .standard
    private(set) var videoQuality: VideoQuality = .automatic
    private(set) var playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
    private(set) var currentPlaybackSeconds: Double = 0
    private(set) var previewImage: UIImage?
    private(set) var isBuffering = false
    private(set) var nextEpisode: JellyfinItem?
    private(set) var playlist: [JellyfinItem]
    private(set) var currentPlaylistIndex = 0
    private(set) var isAdvancingPlaylist = false
    private(set) var isPlaying = true
    /// The video that just played to its end, until the viewer goes back or cancels the countdown.
    private var finishedItemID: String?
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
    private var itemStatusObserver: NSKeyValueObservation?
    private var playerStatusObserver: NSKeyValueObservation?
    private var preparationGeneration = PlaybackPreparationGeneration()
    private let remoteControls = PlaybackRemoteControls()
    private let preferencesStore: PlaybackPreferencesStore
    private let presentableMessage: @MainActor (Error) -> String?
    let client: JellyfinClient

    init(
        client: JellyfinClient,
        item: JellyfinItem,
        queue: [JellyfinItem] = [],
        preferencesStore: PlaybackPreferencesStore = PlaybackPreferencesStore(),
        presentableMessage: @escaping @MainActor (Error) -> String?
    ) {
        self.client = client
        self.preferencesStore = preferencesStore
        self.presentableMessage = presentableMessage
        playlist = queue.isEmpty ? [item] : queue
        currentPlaylistIndex = playlist.firstIndex(of: item) ?? 0
    }

    var item: JellyfinItem {
        playlist[min(currentPlaylistIndex, playlist.count - 1)]
    }

    var isMusic: Bool { item.type == "Audio" }

    var hasTimeline: Bool {
        !isMusic && (!playbackContext.chapters.isEmpty || playbackContext.trickplay != nil)
    }

    /// Ends playback for good. A video that's still being prepared won't start afterwards.
    func stop() {
        _ = preparationGeneration.begin()
        stopPlayer()
    }

    func cancelAutoplay() {
        finishedItemID = nil
    }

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
        finishedItemID = nil
        retryPositionTicks = startTimeTicks
        retryMediaSourceID = mediaSourceID
        errorMessage = nil
        do {
            try configureAudioSession()
            if let samples = AppState.samples {
                let plan = samples.playbackPlan(
                    for: item,
                    startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0,
                    audioStreamIndex: audioStreamIndex,
                    subtitleStreamIndex: subtitleStreamIndex
                )
                guard preparationGeneration.isCurrent(generation) else { return }
                let nextPlayer = AVPlayer()
                player = nextPlayer
                playbackPlan = plan
                selectedAudioIndex = plan.selectedAudioIndex
                selectedSubtitleIndex = plan.selectedSubtitleIndex
                nextPlayer.defaultRate = playbackSpeed
                currentPlaybackSeconds = Double(plan.startTimeTicks) / 10_000_000
                // Sample videos have no media, so they wait for the viewer instead of pretending to play.
                isPlaying = isMusic
                if !isMusic {
                    loadPlaybackContext(for: item.id)
                }
                startRemoteControls(for: nextPlayer)
                loadNextEpisode(for: plan.itemID)
                return
            }
            let preferences = preferencesStore.load()
            let plan = try await client.playbackPlan(
                for: item,
                startTimeTicks: startTimeTicks,
                audioStreamIndex: audioStreamIndex,
                subtitleStreamIndex: subtitleStreamIndex,
                mediaSourceID: mediaSourceID,
                languages: isMusic ? PlaybackLanguages() : preferences.languages,
                maxBitrate: preferences.videoQuality.maxBitrate(
                    isDataLimited: NetworkConditions.shared.isDataLimited
                )
            )
            guard preparationGeneration.isCurrent(generation) else { return }
            let nextPlayer = await makePlayer(for: plan)
            guard preparationGeneration.isCurrent(generation) else { return }
            player = nextPlayer
            playbackPlan = plan
            selectedAudioIndex = plan.selectedAudioIndex
            selectedSubtitleIndex = plan.selectedSubtitleIndex
            currentPlaybackSeconds = Double(plan.startTimeTicks) / 10_000_000
            isPlaying = true
            installProgressObserver(on: nextPlayer)
            if !isMusic {
                loadPlaybackContext(for: item.id)
            }
            startRemoteControls(for: nextPlayer)
            loadNextEpisode(for: plan.itemID)
            try? await client.reportPlaybackStarted(plan)
            // The viewer may have closed the player while the server was answering.
            guard preparationGeneration.isCurrent(generation) else { return }
            nextPlayer.play()
            observePlaybackStatus(nextPlayer)
            nextPlayer.rate = playbackSpeed
        } catch {
            guard preparationGeneration.isCurrent(generation) else { return }
            if let message = presentableMessage(error) {
                errorMessage = message
            }
        }
    }

    private func startRemoteControls(for player: AVPlayer) {
        remoteControls.start(
            player: player,
            item: item,
            client: client,
            previousTrack: currentPlaylistIndex > 0 ? playPreviousTrack : nil,
            nextTrack: currentPlaylistIndex < playlist.count - 1 ? playNextTrack : nil
        )
    }

    private func makePlayer(for plan: PlaybackPlan) async -> AVPlayer {
        let asset = AVURLAsset(
            url: plan.url,
            options: [
                "AVURLAssetHTTPHeaderFieldsKey": client.mediaRequestHeaders
            ]
        )
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.textStyleRules = subtitleStyleRules
        let player = AVPlayer(playerItem: playerItem)
        player.defaultRate = playbackSpeed
        if !isMusic {
            // The viewer's choices in this app decide the tracks, not the device language.
            player.appliesMediaSelectionCriteriaAutomatically = false
            await selectSubtitles(for: plan, in: asset, playerItem: playerItem)
        }
        if plan.startTimeTicks > 0 {
            await player.seek(to: CMTime(
                seconds: Double(plan.startTimeTicks) / 10_000_000,
                preferredTimescale: 1_000
            ))
        }
        return player
    }

    private func selectSubtitles(
        for plan: PlaybackPlan,
        in asset: AVURLAsset,
        playerItem: AVPlayerItem
    ) async {
        // Playback should continue without subtitles if the list can't be read.
        guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }
        let wantsSubtitles = (plan.selectedSubtitleIndex ?? -1) >= 0
        playerItem.select(wantsSubtitles ? group.defaultOption : nil, in: group)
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

    func seek(to seconds: Double) {
        if let player {
            pendingSeeks += 1
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 1_000)) { [weak self, weak player] _ in
                Task { @MainActor in
                    guard let self, let player, player === self.player else { return }
                    self.pendingSeeks -= 1
                }
            }
        }
        currentPlaybackSeconds = seconds
        finishedItemID = nil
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
        retryPositionTicks = Int64(currentPlaybackSeconds * 10_000_000)
        retryMediaSourceID = playbackPlan?.mediaSourceID
        errorMessage = error.map { UserFacingError.message(for: $0) }
            ?? "Playback was interrupted. Try again."
    }

    func togglePlayback() {
        guard let player else { return }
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
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: track?.index ?? -1)
    }

    private func switchTracks(audioIndex: Int?, subtitleIndex: Int?) async {
        guard let plan = playbackPlan, let player else { return }
        let currentSeconds = player.currentTime().seconds
        let currentTicks = Int64((currentSeconds.isFinite ? currentSeconds : 0) * 10_000_000)
        if AppState.samples == nil {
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
        ) { [weak self, client] time in
            let positionTicks = Int64(time.seconds * 10_000_000)
            Task { @MainActor in
                self?.remoteControls.update(player: player)
            }
            Task {
                try? await client.reportPlaybackProgress(
                    plan,
                    positionTicks: positionTicks,
                    isPaused: player.timeControlStatus == .paused
                )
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

    private func updatePosition(seconds: Double, player: AVPlayer) async {
        guard player === self.player else { return }
        if pendingSeeks == 0 {
            currentPlaybackSeconds = max(seconds, 0)
        }
        if player.timeControlStatus == .playing {
            // The viewer went back with the system's controls.
            finishedItemID = nil
        }
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if !isMusic, let duration = player.currentItem?.duration.seconds,
           duration.isFinite,
           seconds >= max(0, duration - 0.25) {
            await advancePlaylistIfNeeded()
        }
    }

    func advancePlaylistIfNeeded() async {
        guard !isAdvancingPlaylist,
              currentPlaylistIndex < playlist.count - 1 else {
            return
        }
        isAdvancingPlaylist = true
        currentPlaylistIndex += 1
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        await prepare(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    func playMusicTrack(at index: Int) async {
        guard !isAdvancingPlaylist, playlist.indices.contains(index), index != currentPlaylistIndex else {
            return
        }
        isAdvancingPlaylist = true
        currentPlaylistIndex = index
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        await prepare(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    private func playPreviousTrack() {
        Task { await playMusicTrack(at: currentPlaylistIndex - 1) }
    }

    private func playNextTrack() {
        Task { await advancePlaylistIfNeeded() }
    }

    func playNextEpisode() async {
        guard let nextEpisode, !isAdvancingPlaylist else { return }
        isAdvancingPlaylist = true
        playlist.append(nextEpisode)
        currentPlaylistIndex = playlist.count - 1
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        await prepare(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    private func observePlaybackStatus(_ player: AVPlayer) {
        itemStatusObserver?.invalidate()
        playerStatusObserver?.invalidate()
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
                self.isBuffering = observed.timeControlStatus == .waitingToPlayAtSpecifiedRate
            }
        }
        itemStatusObserver = player.currentItem?.observe(\.status, options: [.new]) { [weak self, weak player] item, _ in
            if item.status == .failed {
                let error = item.error
                Task { @MainActor in
                    guard let self, let player, player === self.player else { return }
                    self.handlePlaybackFailure(error)
                }
            }
        }
    }

    private func playbackEnded() async {
        if !isMusic {
            finishedItemID = item.id
        } else if currentPlaylistIndex == playlist.count - 1 {
            rewindMusic()
        } else {
            await advancePlaylistIfNeeded()
        }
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
            nextEpisode = episode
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

    var shouldPromptForNextEpisode: Bool {
        guard currentPlaylistIndex == playlist.count - 1,
              nextEpisode != nil,
              let durationTicks = item.runTimeTicks else {
            return false
        }
        let duration = Double(durationTicks) / 10_000_000
        return currentPlaybackSeconds >= max(0, duration - 60)
    }

    private func stopPlayer() {
        remoteControls.stop()
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
        playerStatusObserver?.invalidate()
        playerStatusObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        isBuffering = false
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
        guard let playbackPlan else {
            player = nil
            return
        }
        // A failed player can report the beginning, which would erase the viewer's place on the server.
        let hasFailed = player?.currentItem?.status == .failed
        let positionSeconds = hasFailed ? currentPlaybackSeconds : player?.currentTime().seconds ?? 0
        let positionTicks = Int64((positionSeconds.isFinite ? positionSeconds : 0) * 10_000_000)
        if AppState.samples == nil {
            Task {
                try? await client.reportPlaybackStopped(
                    playbackPlan,
                    positionTicks: positionTicks,
                    failed: hasFailed
                )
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
