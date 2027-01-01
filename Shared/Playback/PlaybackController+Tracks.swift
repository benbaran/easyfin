@preconcurrency import AVFoundation
import CinewispCore
import CoreMedia

/// Sound, subtitles, and picture quality.
extension PlaybackController {
    /// Shows the subtitles that a stream starts with.
    func selectSubtitles(for plan: PlaybackPlan, in playerItem: AVPlayerItem) async {
        // Playback should continue without subtitles if the list can't be read.
        guard let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible),
              // Someone may have chosen others meanwhile.
              playerItem !== player?.currentItem || plan.selectedSubtitleIndex == selectedSubtitleIndex else { return }
        let option = (plan.selectedSubtitleIndex ?? -1) >= 0 ? group.defaultOption : nil
        playerItem.select(option, in: group)
        guard let option, playerItem === player?.currentItem else { return }
        shownSubtitles = (group, option)
    }

    /// Shows the subtitles that an original starts with. A stream brings its own.
    func startSubtitles(for plan: PlaybackPlan) async {
        guard plan.isOriginal, !isMusic, let playerItem = player?.currentItem else { return }
        guard !isLocal else {
            await showLocalSubtitles()
            return
        }
        // The file may turn on some that nobody chose.
        let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible)
        // Someone may have chosen others meanwhile.
        guard playerItem === player?.currentItem, plan.selectedSubtitleIndex == selectedSubtitleIndex else { return }
        if let group {
            playerItem.select(nil, in: group)
        }
        guard let track = plan.subtitleTracks.first(where: { $0.index == plan.selectedSubtitleIndex }),
              isStillWanted(track.index, in: playerItem) else { return }
        if track.isText, await showOriginalSubtitles(track, in: playerItem) { return }
        guard isStillWanted(track.index, in: playerItem) else { return }
        await openAsStream()
    }

    /// Apple TV's player often turns subtitles off just after a video is ready, without telling anyone.
    func keepSubtitlesOn() {
        guard let shownSubtitles, let playerItem = player?.currentItem,
              playerItem.currentMediaSelection.selectedMediaOption(in: shownSubtitles.group) == nil else { return }
        playerItem.select(shownSubtitles.option, in: shownSubtitles.group)
    }

    func updateVideoQuality(_ quality: VideoQuality) async {
        guard quality != videoQuality else { return }
        isQualityLowered = false
        videoQuality = quality
        preferencesStore.update { $0.videoQuality = quality }
        // The library would send the very same video again.
        if maxBitrate == openedBitrate || (playbackPlan?.isOriginal == true && maxBitrate > openedBitrate) { return }
        // Reopens the video at the same moment with the new choice.
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
    }

    func updateSubtitleAppearance(_ appearance: SubtitleAppearance) {
        subtitleAppearance = appearance
        preferencesStore.update { $0.subtitleAppearance = appearance }
        player?.currentItem?.textStyleRules = subtitleStyleRules
    }

    var subtitleStyleRules: [AVTextStyleRule]? {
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
        guard track.index != selectedAudioIndex else { return }
        // The menu shows the choice right away, even if the sound takes a moment.
        selectedAudioIndex = track.index
        if await playOriginalSound(track) { return }
        recovery.usesOriginalTracks = recovery.usesOriginalTracks && playbackPlan?.isOriginal != true
        await switchTracks(audioIndex: track.index, subtitleIndex: selectedSubtitleIndex)
    }

    /// An original file holds every language, so the player changes them by itself. A stream only has the one it was
    /// made with.
    private func playOriginalSound(_ track: PlaybackTrack) async -> Bool {
        guard !recovery.usesServerSubtitlePlaylists, await selectOriginalSound(track.index) else { return false }
        return true
    }

    /// - Returns: `false` if the player can't find it in the file.
    func selectOriginalSound(_ index: Int?) async -> Bool {
        guard let plan = playbackPlan, plan.isOriginal, !isMusic, let playerItem = player?.currentItem,
              let position = plan.audioTracks.firstIndex(where: { $0.index == index }) else { return false }
        let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .audible)
        // Someone may choose another before this one is here.
        guard index == selectedAudioIndex else { return true }
        // With as many as the library lists, it's certain which is which.
        guard let group, playerItem === player?.currentItem,
              group.options.count == plan.audioTracks.count, group.options[position].isPlayable else { return false }
        playerItem.select(group.options[position], in: group)
        playbackPlan?.selectedAudioIndex = index
        choseOriginalSound = true
        return true
    }

    /// - Parameter track: The subtitles to show, or `nil` to turn them off.
    func chooseSubtitles(_ track: PlaybackTrack?) async {
        if track == nil {
            preferencesStore.update { $0.languages.subtitles = .off }
        } else if let language = track?.language {
            preferencesStore.update { $0.languages.subtitles = .language(language) }
        }
        subtitleDelay = 0
        if await showSubtitles(track) { return }
        if playbackPlan?.isOriginal == true, track?.isText == true {
            // The words can't be read, so sending the original again wouldn't help.
            recovery.usesOriginalTracks = false
        }
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: track?.index ?? -1)
    }

    /// Changes the subtitles while the video goes on.
    /// - Returns: `false` if the library must make another stream for them.
    private func showSubtitles(_ track: PlaybackTrack?) async -> Bool {
        guard let plan = playbackPlan else { return false }
        // The library draws subtitles made of pictures into the video itself.
        let isPicture = plan.subtitleTracks.contains { $0.index == selectedSubtitleIndex && !$0.isText }
        guard isLocal || !isPicture && track?.isText != false else { return false }
        // The menu shows the choice right away, even if the words take a moment.
        selectedSubtitleIndex = track?.index ?? -1
        playbackPlan?.selectedSubtitleIndex = selectedSubtitleIndex
        if simulation != nil { return true }
        if isLocal {
            await showLocalSubtitles()
            return true
        }
        guard let playerItem = player?.currentItem else { return false }
        if plan.holdsTextSubtitles {
            return await selectSubtitles(track, among: plan.subtitleTracks.filter(\.isText), in: playerItem) { $0.mediaType == .subtitle }
        }
        return await showOriginalSubtitles(track, in: playerItem)
    }

    /// An original can hold words that the player shows by itself, at once. The app draws all others.
    private func showOriginalSubtitles(_ track: PlaybackTrack?, in playerItem: AVPlayerItem) async -> Bool {
        let tracks = playbackPlan?.subtitleTracks.filter { $0.isText && !$0.isExternal } ?? []
        if track.map(tracks.contains) ?? true, await selectSubtitles(track, among: tracks, in: playerItem, { option in
            // The player adds an option for only the foreign parts of each language.
            [.subtitle, .text].contains(option.mediaType) && !option.hasMediaCharacteristic(.containsOnlyForcedSubtitles)
        }) {
            return true
        }
        guard let track else {
            drawnSubtitles.stop()
            await showWordsInSmallWindow()
            return true
        }
        return await drawSubtitles(track.index)
    }

    /// An original goes on with its new subtitles. A stream was made with the old numbers of its tracks.
    private func showSubtitles(_ added: PlaybackTrack, addedTo tracks: MediaTracks, audioIndex: Int?) async -> Bool {
        guard playbackPlan?.isOriginal == true, simulation == nil else { return false }
        playbackPlan?.audioTracks = tracks.audio
        playbackPlan?.subtitleTracks = tracks.subtitles
        playbackPlan?.selectedAudioIndex = audioIndex
        selectedAudioIndex = audioIndex
        // The old choice may have the number of another track now.
        selectedSubtitleIndex = -1
        return await showSubtitles(added)
    }

    /// Lets the player show subtitles that are part of the video.
    private func selectSubtitles(
        _ track: PlaybackTrack?,
        among tracks: [PlaybackTrack],
        in playerItem: AVPlayerItem,
        _ isListed: (AVMediaSelectionOption) -> Bool
    ) async -> Bool {
        let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible)
        guard isStillWanted(track?.index ?? -1, in: playerItem) else { return true }
        // The library lists them in the same order. A stream can also hold captions that it knows nothing about.
        guard let group, case let options = group.options.filter(isListed),
              options.count == tracks.count else { return false }
        drawnSubtitles.stop()
        let option = track.flatMap { tracks.firstIndex(of: $0) }.map { options[$0] }
        shownSubtitles = option.map { (group, $0) }
        playerItem.select(option, in: group)
        await showWordsInSmallWindow()
        return true
    }

    /// Draws the words over the video, where the player can't show them.
    private func drawSubtitles(_ index: Int) async -> Bool {
        // Whatever the app draws stays on this device.
        guard !isOnTelevision, let playerItem = player?.currentItem,
              let plan = playbackPlan, let source = plan.mediaSourceID else { return false }
        let words = try? await client.subtitleData(itemID: plan.itemID, mediaSourceID: source, index: index)
        guard isStillWanted(index, in: playerItem), let player else { return true }
        guard let words, !isOnTelevision else { return false }
        shownSubtitles = nil
        if plan.holdsTextSubtitles || plan.isOriginal, let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible) {
            guard isStillWanted(index, in: playerItem) else { return true }
            playerItem.select(nil, in: group)
        }
        startDrawing(SubtitleCues(String(bytes: words, encoding: .utf8) ?? ""), on: player)
        return true
    }

    private func startDrawing(_ cues: SubtitleCues?, on player: AVPlayer) {
        drawnSubtitles.start(cues, on: player) { [weak self] in self?.subtitleDelay ?? 0 }
        Task { await showWordsInSmallWindow() }
    }

    /// Someone may choose others, or close the video, before these are here.
    private func isStillWanted(_ index: Int, in playerItem: AVPlayerItem) -> Bool {
        index == selectedSubtitleIndex && playerItem === player?.currentItem
    }

    var offersSubtitles: Bool {
        canFindSubtitles || playbackPlan?.subtitleTracks.isEmpty == false
    }

    /// Only text can move. Over AirPlay, the other screen gets its subtitles straight from the server.
    var canMoveSubtitles: Bool {
        if isLocal || drawnSubtitles.isRunning { return drawnSubtitles.isAvailable }
        guard let plan = playbackPlan, plan.isOriginal ? !recovery.usesServerSubtitlePlaylists : plan.needsSubtitleCorrection else { return false }
        return plan.subtitleTracks.contains { $0.index == selectedSubtitleIndex && $0.isText }
    }

    func updateSubtitleDelay(_ delay: Double) async {
        guard delay != subtitleDelay else { return }
        subtitleDelay = delay
        // The player can't move subtitles, but the ones that the app draws can appear at any time.
        guard !isLocal, !drawnSubtitles.isRunning, simulation == nil else {
            await showWordsInSmallWindow()
            return
        }
        if let index = selectedSubtitleIndex, await drawSubtitles(index) { return }
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
    }

    func showLocalSubtitles() async {
        guard isLocal else { return }
        drawnSubtitles.stop()
        guard let index = selectedSubtitleIndex, index >= 0, let localVideos, let playerItem = player?.currentItem else { return }
        let cues = await localVideos.subtitles(for: item, index: index)
        guard isStillWanted(index, in: playerItem), let player else { return }
        startDrawing(cues, on: player)
    }

    func checkSubtitlePermission() {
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
        try await client.subtitleMatches(for: item.id, language: language)
    }

    /// Adds the subtitles to the library and shows them.
    func addSubtitles(_ match: SubtitleMatch, in language: String) async throws {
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
            let audioIndex = now.audioIndex(matching: selectedAudioIndex, in: before)
            if await showSubtitles(added, addedTo: now, audioIndex: audioIndex) { return }
            await switchTracks(audioIndex: audioIndex, subtitleIndex: added.index)
            return
        }
        throw PlaybackProblem.subtitlesNotReady
    }

    /// The player can't find what someone chose in the original, so the library makes a stream that has it.
    func openAsStream() async {
        // Some libraries send the original whatever they're asked for.
        guard recovery.usesOriginalTracks else { return }
        recovery.usesOriginalTracks = false
        let episodes = unattendedEpisodes
        await switchTracks(audioIndex: selectedAudioIndex, subtitleIndex: selectedSubtitleIndex)
        // Nobody touched anything.
        unattendedEpisodes = episodes
    }

    func switchTracks(audioIndex: Int?, subtitleIndex: Int?) async {
        guard let plan = playbackPlan, let player else { return }
        unattendedEpisodes = 0
        let currentTicks = Ticks.count(in: viewerPosition(in: player))
        let generation = preparationGeneration.current
        await reports.interrupt(plan, at: currentTicks, to: client)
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
}
