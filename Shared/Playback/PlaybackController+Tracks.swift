@preconcurrency import AVFoundation
import CinewispCore
import CoreMedia

/// Sound, subtitles, and picture quality.
extension PlaybackController {
    func selectSubtitles(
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
        if isLocal { return drawnSubtitles.isAvailable }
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

    func showLocalSubtitles(for plan: PlaybackPlan) async {
        drawnSubtitles.stop()
        guard isLocal, let index = selectedSubtitleIndex, index >= 0, let localVideos else { return }
        let cues = await localVideos.subtitles(for: item, index: index)
        guard plan == playbackPlan, index == selectedSubtitleIndex, let player, !drawnSubtitles.isRunning else { return }
        drawnSubtitles.start(cues, on: player) { [weak self] in self?.subtitleDelay ?? 0 }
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

    func switchTracks(audioIndex: Int?, subtitleIndex: Int?) async {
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
}
