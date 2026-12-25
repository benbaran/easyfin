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
    private(set) var isMusicPlaying = true
    /// The video that just played to its end, until the viewer goes back or cancels the countdown.
    private var finishedItemID: String?
    /// Where Try Again should begin, or `nil` to use the item's saved position.
    private var retryPositionTicks: Int64?
    private var retryMediaSourceID: String?
    private var hasSimulatedFailure = false
    private var lastPreviewTileIndex: Int?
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
            if AppState.isFixtureMode {
                let plan = demoPlan(
                    audioStreamIndex: audioStreamIndex,
                    subtitleStreamIndex: subtitleStreamIndex,
                    startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0
                )
                guard preparationGeneration.isCurrent(generation) else { return }
                let nextPlayer = AVPlayer()
                player = nextPlayer
                playbackPlan = plan
                selectedAudioIndex = plan.selectedAudioIndex
                selectedSubtitleIndex = plan.selectedSubtitleIndex
                nextPlayer.defaultRate = playbackSpeed
                currentPlaybackSeconds = Double(plan.startTimeTicks) / 10_000_000
                isMusicPlaying = true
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
            isMusicPlaying = true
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

    private func demoPlan(
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        startTimeTicks: Int64
    ) -> PlaybackPlan {
        PlaybackPlan(
            itemID: item.id,
            url: URL(fileURLWithPath: "/"),
            mediaSourceID: "demo-source",
            playSessionID: "demo-session",
            playMethod: "DirectPlay",
            startTimeTicks: startTimeTicks,
            audioTracks: [
                PlaybackTrack(index: 1, name: "English", isDefault: true),
                PlaybackTrack(index: 2, name: "Director's commentary", isDefault: false)
            ],
            subtitleTracks: [
                PlaybackTrack(index: 3, name: "English", isDefault: true),
                PlaybackTrack(index: 4, name: "Spanish", isDefault: false)
            ],
            selectedAudioIndex: audioStreamIndex ?? 1,
            selectedSubtitleIndex: subtitleStreamIndex ?? 3
        )
    }

    private func loadPlaybackContext(for itemID: String) {
        if AppState.isFixtureMode {
            playbackContext = PlaybackContext(
                chapters: [
                    PlaybackChapter(id: 0, name: "Opening", startTicks: 0),
                    PlaybackChapter(id: 1, name: "The journey begins", startTicks: 2_400_000_000),
                    PlaybackChapter(id: 2, name: "The turning point", startTicks: 8_400_000_000)
                ],
                segments: [
                    PlaybackSegment(
                        id: "demo-intro",
                        type: "Intro",
                        startTicks: 0,
                        endTicks: 600_000_000
                    ),
                    PlaybackSegment(
                        id: "demo-recap",
                        type: "Recap",
                        startTicks: 3_600_000_000,
                        endTicks: 4_200_000_000
                    )
                ],
                trickplay: nil
            )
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

    func seek(to seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 1_000))
        currentPlaybackSeconds = seconds
        finishedItemID = nil
        if AppState.isFixtureMode, let durationTicks = item.runTimeTicks,
           seconds >= Double(durationTicks) / 10_000_000 - 1 {
            // Sample videos have no media, so choosing the last moment finishes them.
            finishedItemID = item.id
        }
        if AppState.isUITestingPlaybackFailure, !hasSimulatedFailure {
            hasSimulatedFailure = true
            handlePlaybackFailure(JellyfinClientError.transport("Fixture playback failure"))
        }
    }

    private func handlePlaybackFailure(_ error: Error?) {
        player?.pause()
        retryPositionTicks = Int64(currentPlaybackSeconds * 10_000_000)
        retryMediaSourceID = playbackPlan?.mediaSourceID
        errorMessage = error.map { UserFacingError.message(for: $0) }
            ?? "Playback was interrupted. Try again."
    }

    func toggleMusicPlayback() {
        guard let player else { return }
        if isMusicPlaying {
            player.pause()
        } else {
            player.play()
        }
        isMusicPlaying.toggle()
        remoteControls.update(player: player)
    }

    func togglePlayback() {
        guard let player else { return }
        if isMusic {
            toggleMusicPlayback()
            return
        }
        if player.timeControlStatus == .playing {
            player.pause()
        } else {
            player.play()
        }
        remoteControls.update(player: player)
    }

    func loadPreview(at seconds: Double) async {
        guard let trickplay = playbackContext.trickplay,
              let plan = playbackPlan,
              let position = trickplay.tilePosition(for: seconds),
              lastPreviewTileIndex != position.tileIndex else {
            return
        }
        lastPreviewTileIndex = position.tileIndex
        do {
            let data = try await client.trickplayTile(
                itemID: plan.itemID,
                tileIndex: position.tileIndex,
                width: trickplay.width,
                mediaSourceID: plan.mediaSourceID
            )
            guard let image = UIImage(data: data),
                  let cgImage = image.cgImage else {
                return
            }
            let cropRect = CGRect(
                x: position.column * trickplay.thumbnailWidth,
                y: position.row * trickplay.thumbnailHeight,
                width: trickplay.thumbnailWidth,
                height: trickplay.thumbnailHeight
            )
            guard let thumbnail = cgImage.cropping(to: cropRect) else { return }
            previewImage = UIImage(cgImage: thumbnail)
        } catch {
            previewImage = nil
        }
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
        if !AppState.isFixtureMode {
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
        currentPlaybackSeconds = max(seconds, 0)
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
        if isMusic {
            playerStatusObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observed, _ in
                Task { @MainActor in
                    guard let self, observed === self.player else { return }
                    self.isMusicPlaying = observed.timeControlStatus != .paused
                }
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
        isMusicPlaying = false
    }

    private func loadNextEpisode(for itemID: String) {
        nextEpisode = nil
        if AppState.isFixtureMode {
            nextEpisode = AppState.demoEpisode(after: item)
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
        if !AppState.isFixtureMode {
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
