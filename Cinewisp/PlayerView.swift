@preconcurrency import AVFoundation
import AVKit
import CoreMedia
import MediaPlayer
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct PlayerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var playbackPlan: PlaybackPlan?
    @State private var errorMessage: String?
    @State private var progressObserver: Any?
    @State private var selectedAudioIndex: Int?
    @State private var selectedSubtitleIndex: Int?
    @State private var playbackSpeed: Float = 1
    @State private var subtitleAppearance: SubtitleAppearance = .standard
    @State private var playbackContext = PlaybackContext(chapters: [], segments: [], trickplay: nil)
    @State private var currentPlaybackSeconds: Double = 0
    @State private var isShowingTimeline = false
    @State private var previewSeconds: Double = 0
    @State private var previewImage: UIImage?
    @State private var lastPreviewTileIndex: Int?
    @State private var positionObserver: Any?
    @State private var itemStatusObserver: NSKeyValueObservation?
    @State private var playerStatusObserver: NSKeyValueObservation?
    @State private var isBuffering = false
    @State private var nextEpisode: JellyfinItem?
    /// The video that just played to its end, until the viewer goes back or cancels the countdown.
    @State private var finishedItemID: String?
    /// Where Try Again should begin, or `nil` to use the item's saved position.
    @State private var retryPositionTicks: Int64?
    @State private var retryMediaSourceID: String?
    @State private var hasSimulatedFailure = false
    @FocusState private var isTimelineDoneFocused: Bool
    @State private var currentPlaylistIndex = 0
    @State private var isAdvancingPlaylist = false
    @State private var isMusicPlaying = true
    @State private var playlist: [JellyfinItem]
    @State private var preparationGeneration = PlaybackPreparationGeneration()
    @StateObject private var remoteControls = PlaybackRemoteControls()
    private let preferencesStore = PlaybackPreferencesStore()
    private let client: JellyfinClient

    init(
        client: JellyfinClient,
        item: JellyfinItem,
        playlistItems: [JellyfinItem] = []
    ) {
        self.client = client
        let playlist = playlistItems.isEmpty ? [item] : playlistItems
        _playlist = State(initialValue: playlist)
        _currentPlaylistIndex = State(
            initialValue: playlist.firstIndex(of: item) ?? 0
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let errorMessage {
                playbackError(errorMessage)
            } else if let player {
                if item.type == "Audio" {
                    musicPlayer(player)
                } else {
                    ZStack {
#if os(iOS)
                        NativePlayerView(
                            player: player
                        )
                        .ignoresSafeArea()
#else
                        NativePlayerView(player: player)
                            .ignoresSafeArea()
                            // The full-screen player would otherwise take focus from the countdown's buttons.
                            .disabled(autoplayEpisode != nil)
#endif
                        if AppState.isFixtureMode {
                            demoPlaybackOverlay
                        }
                        if isBuffering && !AppState.isFixtureMode {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .scaleEffect(1.2)
                                Text("Getting the video ready…")
                                    .font(.headline)
                            }
                            .foregroundStyle(.white)
                            .padding(24)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                }
            } else {
                ProgressView(item.type == "Audio" ? "Getting your music ready..." : "Getting your video ready...")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
        }
#if os(tvOS)
        .onPlayPauseCommand(perform: togglePlayback)
        .videoMoveCommands(
            enabled: item.type != "Audio" && !isShowingTimeline && autoplayEpisode == nil,
            perform: handleRemoteMove
        )
        .onExitCommand(perform: handleExitCommand)
#endif
        .task {
            await preparePlayback()
        }
        .onDisappear {
            _ = preparationGeneration.begin()
            stopPlayback()
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            guard let finishedItem = notification.object as? AVPlayerItem,
                  finishedItem === player?.currentItem else { return }
            if item.type != "Audio" {
                finishedItemID = item.id
            } else if currentPlaylistIndex == playlist.count - 1 {
                player?.seek(to: .zero)
                player?.pause()
                isMusicPlaying = false
            } else {
                Task { await advancePlaylistIfNeeded() }
            }
        }
        .accessibilityHidden(isShowingTimeline)
#if os(iOS)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isShowingTimeline {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close player", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 12)
                    AirPlayButton()
                        .frame(width: 44, height: 44)
                        .background(.thinMaterial, in: Circle())
                        .accessibilityLabel("Choose playback destination")
                        .accessibilityIdentifier("airPlayButton")
                    if item.type != "Audio", !playbackContext.chapters.isEmpty || playbackContext.trickplay != nil {
                        chaptersButton
                    }
                    if item.type != "Audio", playbackPlan != nil {
                        trackMenu
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
#else
        .overlay(alignment: .topTrailing) {
            if !isShowingTimeline {
                HStack(spacing: 12) {
                    if item.type != "Audio", !playbackContext.chapters.isEmpty || playbackContext.trickplay != nil {
                        chaptersButton
                    }
                    if item.type != "Audio", playbackPlan != nil {
                        trackMenu
                    }
                }
                .padding(24)
            }
        }
#endif
        .overlay(alignment: .bottomTrailing) {
            if !isShowingTimeline, item.type != "Audio" {
                if let autoplayEpisode {
                    AutoplayCountdownView(episode: autoplayEpisode) {
                        Task { await playNextEpisode() }
                    } onCancel: {
                        finishedItemID = nil
                    }
                    .padding(.horizontal, 32)
                    .padding(.bottom, 80)
                } else {
                    playbackPrompts
                }
            }
        }
        .overlay {
            if isShowingTimeline {
                timelinePanel
            }
        }
    }

    private var item: JellyfinItem {
        playlist[min(currentPlaylistIndex, playlist.count - 1)]
    }

    /// Next Episode and Skip are independent: either can appear without the other.
    private var playbackPrompts: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if shouldPromptForNextEpisode, let nextEpisode {
                Button {
                    Task { await playNextEpisode() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Next Episode")
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.7))
                        Text(nextEpisode.name)
                            .font(.headline)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }
                .accessibilityIdentifier("nextEpisodeButton")
            }
            if let segment = activeSkipSegment, let title = segment.actionTitle {
                Button {
                    seek(to: Double(segment.endTicks) / 10_000_000)
                } label: {
                    Label(title, systemImage: "forward.fill")
                        .font(.headline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
                .accessibilityIdentifier("skipSegmentButton")
            }
        }
        .buttonStyle(.borderedProminent)
        .padding(.horizontal, 32)
        .padding(.bottom, 80)
    }

    private var chaptersButton: some View {
        Button {
            previewSeconds = currentPlaybackSeconds
            isShowingTimeline = true
        } label: {
            Label("Chapters", systemImage: "list.bullet.rectangle")
#if os(iOS)
                .labelStyle(.iconOnly)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: Circle())
#else
                .font(.headline)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.thinMaterial, in: Capsule())
#endif
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chaptersButton")
    }

    private func musicPlayer(_ player: AVPlayer) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "music.note")
                    .font(.system(size: 80))
                    .frame(width: 200, height: 200)
                    .background(.purple.gradient, in: RoundedRectangle(cornerRadius: 24))
                Text("Now Playing")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(item.name)
                    .font(.title.bold())
                    .accessibilityIdentifier("music-now-playing")
                if let artists = item.artists, !artists.isEmpty {
                    Text(artists.joined(separator: ", "))
                }
                if let album = item.album {
                    Text(album)
                        .foregroundStyle(.secondary)
                }
                if AppState.isFixtureMode {
                    Text("Demo playback")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 24) {
                    Button {
                        Task { await playMusicTrack(at: currentPlaylistIndex - 1) }
                    } label: {
                        Label("Previous", systemImage: "backward.end.fill")
#if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
#endif
                    }
                    .disabled(currentPlaylistIndex == 0 || isAdvancingPlaylist)
                    .accessibilityIdentifier("music-previous")
                    Button {
                        toggleMusicPlayback(player)
                    } label: {
                        Label(isMusicPlaying ? "Pause" : "Play", systemImage: isMusicPlaying ? "pause.fill" : "play.fill")
#if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
#endif
                    }
                    .accessibilityIdentifier("music-play-pause")
                    Button {
                        Task { await advancePlaylistIfNeeded() }
                    } label: {
                        Label("Next", systemImage: "forward.end.fill")
#if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
#endif
                    }
                    .disabled(currentPlaylistIndex >= playlist.count - 1 || isAdvancingPlaylist)
                    .accessibilityIdentifier("music-next")
                }
                .buttonStyle(.bordered)
#if os(iOS)
                .labelStyle(.iconOnly)
                .font(.system(size: 22, weight: .semibold))
#endif
                VStack(alignment: .leading, spacing: 12) {
                    Text("Up Next")
                        .font(.headline)
                    ForEach(Array(playlist.enumerated()), id: \.offset) { index, track in
                        Button {
                            Task { await playMusicTrack(at: index) }
                        } label: {
                            HStack {
                                Text(track.name)
                                Spacer()
                                if index == currentPlaylistIndex {
                                    Text("Playing")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(isAdvancingPlaylist || index == currentPlaylistIndex)
                        .accessibilityIdentifier("music-queue-\(index)")
                    }
                }
                .frame(maxWidth: 560)
            }
#if os(iOS)
            .multilineTextAlignment(.center)
            .padding(20)
#else
            .padding(48)
#endif
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
    }

    private func playbackError(_ message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 56))
            Text(item.type == "Audio" ? "This song couldn't start" : "This video couldn't start")
                .font(.title2.bold())
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task { await preparePlayback() }
            }
            .buttonStyle(.borderedProminent)
            Button("Close") {
                dismiss()
            }
            .buttonStyle(.bordered)
        }
        .foregroundStyle(.white)
        .padding(40)
        .frame(maxWidth: 560)
    }

    private func preparePlayback(startingFromCurrentItem: Bool = false) async {
        let preferences = preferencesStore.load()
        playbackSpeed = preferences.playbackSpeed
        subtitleAppearance = preferences.subtitleAppearance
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
        stopPlayback()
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
                if item.type != "Audio" {
                    loadPlaybackContext(for: item.id)
                }
                startRemoteControls(for: nextPlayer)
                loadNextEpisode(for: plan.itemID)
                return
            }
            let plan = try await client.playbackPlan(
                for: item,
                startTimeTicks: startTimeTicks,
                audioStreamIndex: audioStreamIndex,
                subtitleStreamIndex: subtitleStreamIndex,
                mediaSourceID: mediaSourceID,
                languages: item.type == "Audio" ? PlaybackLanguages() : preferencesStore.load().languages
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
            if item.type != "Audio" {
                loadPlaybackContext(for: item.id)
            }
            startRemoteControls(for: nextPlayer)
            loadNextEpisode(for: plan.itemID)
            try? await client.reportPlaybackStarted(plan)
            nextPlayer.play()
            observePlaybackStatus(nextPlayer)
            nextPlayer.rate = playbackSpeed
        } catch {
            guard preparationGeneration.isCurrent(generation) else { return }
            if let message = appState.presentableMessage(for: error) {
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
        if item.type != "Audio" {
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

    private var demoPlaybackOverlay: some View {
        VStack(spacing: 20) {
            Image(systemName: "play.rectangle.on.rectangle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.white.opacity(0.85))
            Text(item.episodeLabel ?? item.name)
                .font(.title2.bold())
            Text("Demo playback")
                .foregroundStyle(.white.opacity(0.65))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [.purple.opacity(0.4), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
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
            guard let context = try? await client.playbackContext(for: itemID) else { return }
            playbackContext = context
        }
    }

    private var activeSkipSegment: PlaybackSegment? {
        let currentTicks = Int64(currentPlaybackSeconds * 10_000_000)
        return playbackContext.segments.first {
            $0.actionTitle != nil && currentTicks >= $0.startTicks && currentTicks < $0.endTicks
        }
    }

    private var timelinePanel: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Choose a moment")
                    .font(.title2.bold())
                Spacer()
                Button("Done") {
                    isShowingTimeline = false
                }
                .focused($isTimelineDoneFocused)
                .accessibilityIdentifier("timelineDoneButton")
            }

            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 420, maxHeight: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Text(timeString(previewSeconds))
                .font(.headline.monospacedDigit())
                .accessibilityIdentifier("timeline-preview-time")

            if let duration = item.runTimeTicks.map({ Double($0) / 10_000_000 }),
               duration > 0 {
#if os(iOS)
                Slider(
                    value: $previewSeconds,
                    in: 0...duration,
                    step: Double(playbackContext.trickplay?.intervalMilliseconds ?? 1_000) / 1_000
                )
                .accessibilityLabel("Playback position")
                .onChange(of: previewSeconds) { _, seconds in
                    Task { await loadPreview(at: seconds) }
                }
#else
                HStack(spacing: 24) {
                    Button {
                        previewSeconds = max(0, previewSeconds - 30)
                    } label: {
                        Label("30 seconds back", systemImage: "gobackward.30")
                    }
                    Button {
                        previewSeconds = min(duration, previewSeconds + 30)
                    } label: {
                        Label("30 seconds forward", systemImage: "goforward.30")
                    }
                }
                .onChange(of: previewSeconds) { _, seconds in
                    Task { await loadPreview(at: seconds) }
                }
#endif

                Button("Play from here") {
                    seek(to: previewSeconds)
                    isShowingTimeline = false
                }
                .buttonStyle(.borderedProminent)
            }

            if !playbackContext.chapters.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(playbackContext.chapters) { chapter in
                            Button {
                                let seconds = Double(chapter.startTicks) / 10_000_000
                                previewSeconds = seconds
                                seek(to: seconds)
                                isShowingTimeline = false
                            } label: {
                                HStack {
                                    Text(chapter.name)
                                    Spacer()
                                    Text(timeString(Double(chapter.startTicks) / 10_000_000))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(28)
        .frame(maxWidth: 640)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
#if os(tvOS)
        .focusSection()
        .defaultFocus($isTimelineDoneFocused, true)
        .onAppear {
            isTimelineDoneFocused = true
        }
        .onExitCommand {
            isShowingTimeline = false
            isTimelineDoneFocused = false
        }
#endif
    }

    private func seek(to seconds: Double) {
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

    private func toggleMusicPlayback(_ player: AVPlayer) {
        if isMusicPlaying {
            player.pause()
        } else {
            player.play()
        }
        isMusicPlaying.toggle()
        remoteControls.update(player: player)
    }

#if os(tvOS)
    private func togglePlayback() {
        guard let player else { return }
        if item.type == "Audio" {
            toggleMusicPlayback(player)
            return
        }
        if player.timeControlStatus == .playing {
            player.pause()
        } else {
            player.play()
        }
        remoteControls.update(player: player)
    }

    private func handleRemoteMove(_ direction: MoveCommandDirection) {
        switch direction {
        case .left:
            seek(to: max(0, currentPlaybackSeconds - 10))
        case .right:
            seek(to: currentPlaybackSeconds + 10)
        case .up:
            if !playbackContext.chapters.isEmpty || playbackContext.trickplay != nil {
                previewSeconds = currentPlaybackSeconds
                isShowingTimeline = true
            }
        case .down:
            isShowingTimeline = false
        @unknown default:
            break
        }
    }

    private func handleExitCommand() {
        if isShowingTimeline {
            isShowingTimeline = false
        } else {
            dismiss()
        }
    }
#endif

    private func loadPreview(at seconds: Double) async {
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

    private func timeString(_ seconds: Double) -> String {
        let total = max(Int(seconds), 0)
        return String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
    }

    private var trackMenu: some View {
        Menu {
                Menu("Playback Speed") {
                    ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { speed in
                        Button {
                            updatePlaybackSpeed(speed)
                        } label: {
                            if playbackSpeed == speed {
                                Label(speedLabel(speed), systemImage: "checkmark")
                            } else {
                                Text(speedLabel(speed))
                            }
                        }
                        .accessibilityIdentifier("playbackSpeedMenu")
                        .accessibilityIdentifier("speed-\(speed)")
                    }
                }

                Menu("Subtitle Style") {
                    ForEach(SubtitleAppearance.allCases) { appearance in
                        Button {
                            updateSubtitleAppearance(appearance)
                        } label: {
                            if subtitleAppearance == appearance {
                                Label(appearance.title, systemImage: "checkmark")
                            } else {
                                Text(appearance.title)
                            }
                        }
                        .accessibilityIdentifier("subtitleAppearanceMenu")
                        .accessibilityIdentifier("subtitle-appearance-\(appearance.rawValue)")
                    }
                }

                if let playbackPlan, !playbackPlan.audioTracks.isEmpty {
                    Menu("Audio") {
                        ForEach(playbackPlan.audioTracks) { track in
                            Button {
                                if let language = track.language {
                                    preferencesStore.update { $0.languages.audio = language }
                                }
                                Task {
                                    await switchTracks(
                                        audioIndex: track.index,
                                        subtitleIndex: selectedSubtitleIndex
                                    )
                                }
                            } label: {
                                if selectedAudioIndex == track.index {
                                    Label(track.name, systemImage: "checkmark")
                                } else {
                                    Text(track.name)
                                }
                            }
                            .accessibilityIdentifier("audio-track-\(track.index)")
                        }
                    }
                }

                if let playbackPlan, !playbackPlan.subtitleTracks.isEmpty {
                    Menu("Subtitles") {
                        Button {
                            preferencesStore.update { $0.languages.subtitles = .off }
                            Task {
                                await switchTracks(
                                    audioIndex: selectedAudioIndex,
                                    subtitleIndex: -1
                                )
                            }
                        } label: {
                            if selectedSubtitleIndex == -1 || selectedSubtitleIndex == nil {
                                Label("Off", systemImage: "checkmark")
                            } else {
                                Text("Off")
                            }
                        }
                        .accessibilityIdentifier("subtitle-track-off")

                        ForEach(playbackPlan.subtitleTracks) { track in
                            Button {
                                if let language = track.language {
                                    preferencesStore.update { $0.languages.subtitles = .language(language) }
                                }
                                Task {
                                    await switchTracks(
                                        audioIndex: selectedAudioIndex,
                                        subtitleIndex: track.index
                                    )
                                }
                            } label: {
                                if selectedSubtitleIndex == track.index {
                                    Label(track.name, systemImage: "checkmark")
                                } else {
                                    Text(track.name)
                                }
                            }
                            .accessibilityIdentifier("subtitle-track-\(track.index)")
                        }
                    }
                }
        } label: {
            Label("Playback Options", systemImage: "slider.horizontal.3")
#if os(iOS)
                .labelStyle(.iconOnly)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: Circle())
#else
                .font(.headline)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.thinMaterial, in: Capsule())
#endif
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trackMenuButton")
    }

    private func speedLabel(_ speed: Float) -> String {
        let number = speed == 1 ? "1" : String(format: "%.2g", speed)
        return "\(number)×"
    }

    private func updatePlaybackSpeed(_ speed: Float) {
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

    private func updateSubtitleAppearance(_ appearance: SubtitleAppearance) {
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
        let playerPlan = playbackPlan
        progressObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 10, preferredTimescale: 1),
            queue: .main
        ) { time in
            guard let playerPlan else { return }
            let positionTicks = Int64(time.seconds * 10_000_000)
            Task { @MainActor in
                remoteControls.update(player: player)
            }
            Task {
                try? await client.reportPlaybackProgress(
                    playerPlan,
                    positionTicks: positionTicks,
                    isPaused: player.timeControlStatus == .paused
                )
            }
        }
        positionObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 1),
            queue: .main
        ) { time in
            Task { @MainActor in
                currentPlaybackSeconds = max(time.seconds, 0)
                if player.timeControlStatus == .playing {
                    // The viewer went back with the system's controls.
                    finishedItemID = nil
                }
                isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                if item.type != "Audio", let duration = player.currentItem?.duration.seconds,
                   duration.isFinite,
                   time.seconds >= max(0, duration - 0.25) {
                    await advancePlaylistIfNeeded()
                }
            }
        }
    }

    private func advancePlaylistIfNeeded() async {
        guard !isAdvancingPlaylist,
              currentPlaylistIndex < playlist.count - 1 else {
            return
        }
        isAdvancingPlaylist = true
        currentPlaylistIndex += 1
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        await preparePlayback(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    private func playMusicTrack(at index: Int) async {
        guard !isAdvancingPlaylist, playlist.indices.contains(index), index != currentPlaylistIndex else {
            return
        }
        isAdvancingPlaylist = true
        currentPlaylistIndex = index
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        await preparePlayback(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    private func playPreviousTrack() {
        Task { await playMusicTrack(at: currentPlaylistIndex - 1) }
    }

    private func playNextTrack() {
        Task { await advancePlaylistIfNeeded() }
    }

    private func playNextEpisode() async {
        guard let nextEpisode, !isAdvancingPlaylist else { return }
        isAdvancingPlaylist = true
        playlist.append(nextEpisode)
        currentPlaylistIndex = playlist.count - 1
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        await preparePlayback(startingFromCurrentItem: true)
        isAdvancingPlaylist = false
    }

    private func observePlaybackStatus(_ player: AVPlayer) {
        itemStatusObserver?.invalidate()
        playerStatusObserver?.invalidate()
        if item.type == "Audio" {
            playerStatusObserver = player.observe(\.timeControlStatus, options: [.initial, .new]) { observed, _ in
                Task { @MainActor in
                    guard observed === self.player else { return }
                    isMusicPlaying = observed.timeControlStatus != .paused
                }
            }
        }
        itemStatusObserver = player.currentItem?.observe(\.status, options: [.new]) { [weak player] item, _ in
            if item.status == .failed {
                let error = item.error
                Task { @MainActor in
                    guard let player, player === self.player else { return }
                    handlePlaybackFailure(error)
                }
            }
        }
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
    private var autoplayEpisode: JellyfinItem? {
        guard finishedItemID == item.id,
              shouldPromptForNextEpisode,
              preferencesStore.load().autoplaysNextEpisode else {
            return nil
        }
        return nextEpisode
    }

    private var shouldPromptForNextEpisode: Bool {
        guard currentPlaylistIndex == playlist.count - 1,
              nextEpisode != nil,
              let durationTicks = item.runTimeTicks else {
            return false
        }
        let duration = Double(durationTicks) / 10_000_000
        return currentPlaybackSeconds >= max(0, duration - 60)
    }

    private func stopPlayback() {
        remoteControls.stop()
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
        playerStatusObserver?.invalidate()
        playerStatusObserver = nil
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
            mode: item.type == "Audio" ? .default : .moviePlayback,
            options: []
        )
        try session.setActive(true)
    }
}

#if os(tvOS)
private extension View {
    @ViewBuilder
    func videoMoveCommands(
        enabled: Bool,
        perform: @escaping (MoveCommandDirection) -> Void
    ) -> some View {
        if enabled {
            onMoveCommand(perform: perform)
        } else {
            self
        }
    }
}
#endif

private struct NativePlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
#if os(iOS)
        controller.entersFullScreenWhenPlaybackBegins = true
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
#endif
        #if os(tvOS)
        controller.appliesPreferredDisplayCriteriaAutomatically = true
        #endif
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.player = player
    }
}

#if os(iOS)
private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.activeTintColor = .systemPurple
        view.tintColor = .white
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif

@MainActor
private final class PlaybackRemoteControls: ObservableObject {
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private weak var player: AVPlayer?
    private var duration: Double?

    func start(
        player: AVPlayer,
        item: JellyfinItem,
        client: JellyfinClient,
        previousTrack: (@MainActor () -> Void)?,
        nextTrack: (@MainActor () -> Void)?
    ) {
        stop()
        self.player = player
        duration = item.runTimeTicks.map { Double($0) / 10_000_000 }
        let isMusic = item.type == "Audio"
        configureCommands()
        if isMusic {
            configureTrackCommands(previousTrack: previousTrack, nextTrack: nextTrack)
        } else {
            configureSkipCommands()
        }
        update(player: player)

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.name,
            MPMediaItemPropertyMediaType: (isMusic ? MPMediaType.music : .movie).rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1
        ]
        if let artist = item.nowPlayingArtist {
            info[MPMediaItemPropertyArtist] = artist
        }
        if isMusic, let album = item.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadArtwork(client: client, item: item)
    }

    func update(player: AVPlayer) {
        let center = MPNowPlayingInfoCenter.default()
        var info = center.nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(player.currentTime().seconds, 0)
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.timeControlStatus == .playing ? player.rate : 0
        center.nowPlayingInfo = info
        center.playbackState = player.timeControlStatus == .playing ? .playing : .paused
    }

    func stop() {
        for (command, target) in commandTargets {
            command.removeTarget(target)
        }
        commandTargets.removeAll()
        player = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func configureCommands() {
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { [weak self] in
            self?.player?.play()
        }
        add(center.pauseCommand) { [weak self] in
            self?.player?.pause()
        }
        add(center.togglePlayPauseCommand) { [weak self] in
            guard let player = self?.player else { return }
            if player.timeControlStatus == .playing {
                player.pause()
            } else {
                player.play()
            }
        }
        commandTargets.append((
            center.changePlaybackPositionCommand,
            center.changePlaybackPositionCommand.addTarget { [weak self] event in
                guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                    return .commandFailed
                }
                Task { @MainActor in
                    self?.player?.seek(to: CMTime(seconds: event.positionTime, preferredTimescale: 1_000))
                }
                return .success
            }
        ))
        center.changePlaybackPositionCommand.isEnabled = true
    }

    private func configureSkipCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.previousTrackCommand.isEnabled = false
        center.nextTrackCommand.isEnabled = false
        add(center.skipBackwardCommand, interval: 30) { [weak self] in
            self?.seek(by: -30)
        }
        add(center.skipForwardCommand, interval: 30) { [weak self] in
            self?.seek(by: 30)
        }
    }

    /// Music shows previous and next buttons, which the system hides while skip buttons are on.
    private func configureTrackCommands(
        previousTrack: (@MainActor () -> Void)?,
        nextTrack: (@MainActor () -> Void)?
    ) {
        let center = MPRemoteCommandCenter.shared()
        center.skipBackwardCommand.isEnabled = false
        center.skipForwardCommand.isEnabled = false
        for (command, action) in [(center.previousTrackCommand, previousTrack), (center.nextTrackCommand, nextTrack)] {
            command.isEnabled = false
            if let action {
                add(command, action: action)
            }
        }
    }

    private func add(_ command: MPRemoteCommand, action: @escaping @MainActor () -> Void) {
        command.isEnabled = true
        commandTargets.append((
            command,
            command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
        ))
    }

    private func add(
        _ command: MPSkipIntervalCommand,
        interval: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) {
        command.isEnabled = true
        command.preferredIntervals = [NSNumber(value: interval)]
        commandTargets.append((
            command,
            command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
        ))
    }

    private func seek(by seconds: Double) {
        guard let player else { return }
        let current = player.currentTime().seconds
        player.seek(to: CMTime(
            seconds: max(0, min(current + seconds, duration ?? Double.infinity)),
            preferredTimescale: 1_000
        ))
    }

    private func loadArtwork(client: JellyfinClient, item: JellyfinItem) {
        Task {
            let image: UIImage?
            if AppState.isFixtureMode {
                image = UIImage(systemName: "play.rectangle.fill")
            } else if let data = try? await client.imageData(for: item, type: "Primary", maxWidth: 1200) {
                image = UIImage(data: data)
            } else {
                return
            }
            guard let image else {
                return
            }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }
}
