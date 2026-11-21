import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var playbackPlan: PlaybackPlan?
    @State private var errorMessage: String?
    @State private var progressObserver: Any?
    @State private var selectedAudioIndex: Int?
    @State private var selectedSubtitleIndex: Int?
    @StateObject private var remoteControls = PlaybackRemoteControls()
    private let client: JellyfinClient
    private let item: JellyfinItem

    init(client: JellyfinClient, item: JellyfinItem) {
        self.client = client
        self.item = item
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                ZStack {
#if os(iOS)
                    NativePlayerView(
                        player: player
                    )
                    .ignoresSafeArea()
#else
                    NativePlayerView(player: player)
                        .ignoresSafeArea()
#endif
                    if AppState.isFixtureMode {
                        demoPlaybackOverlay
                    }
                }
            } else if let errorMessage {
                playbackError(errorMessage)
            } else {
                ProgressView("Getting your video ready...")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
        }
        .task {
            await preparePlayback()
        }
        .onDisappear {
            stopPlayback()
        }
#if os(iOS)
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.largeTitle)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
                    .padding()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
        }
#endif
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 12) {
#if os(iOS)
                AirPlayButton()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Choose playback destination")
                    .accessibilityIdentifier("airPlayButton")
#endif
                if let playbackPlan, !playbackPlan.audioTracks.isEmpty || !playbackPlan.subtitleTracks.isEmpty {
                    trackMenu
                }
            }
            .padding(24)
        }
    }

    private func playbackError(_ message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 56))
            Text("This video couldn't start")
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

    private func preparePlayback() async {
        await preparePlayback(
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            startTimeTicks: playbackPlan?.startTimeTicks
        )
    }

    private func preparePlayback(
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        startTimeTicks: Int64? = nil
    ) async {
        stopPlayback()
        errorMessage = nil
        do {
            try configureAudioSession()
            if AppState.isFixtureMode {
                let plan = demoPlan(
                    audioStreamIndex: audioStreamIndex,
                    subtitleStreamIndex: subtitleStreamIndex,
                    startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0
                )
                let nextPlayer = AVPlayer()
                player = nextPlayer
                playbackPlan = plan
                selectedAudioIndex = plan.selectedAudioIndex
                selectedSubtitleIndex = plan.selectedSubtitleIndex
                remoteControls.start(
                    player: nextPlayer,
                    item: item,
                    plan: plan,
                    artworkURL: client.imageURL(for: item, type: "Primary", maxWidth: 600)
                )
                return
            }
            let plan = try await client.playbackPlan(
                for: item,
                startTimeTicks: startTimeTicks,
                audioStreamIndex: audioStreamIndex,
                subtitleStreamIndex: subtitleStreamIndex
            )
            let asset = AVURLAsset(
                url: plan.url,
                options: [
                    "AVURLAssetHTTPHeaderFieldsKey": [
                        "X-MediaBrowser-Token": client.session.accessToken
                    ]
                ]
            )
            let nextPlayer = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            let startTime = CMTime(
                seconds: Double(plan.startTimeTicks) / 10_000_000,
                preferredTimescale: 1_000
            )
            if plan.startTimeTicks > 0 {
                await nextPlayer.seek(to: startTime)
            }
            player = nextPlayer
            playbackPlan = plan
            selectedAudioIndex = plan.selectedAudioIndex
            selectedSubtitleIndex = plan.selectedSubtitleIndex
            installProgressObserver(on: nextPlayer)
            remoteControls.start(
                player: nextPlayer,
                item: item,
                plan: plan,
                artworkURL: client.imageURL(for: item, type: "Primary", maxWidth: 1200)
            )
            try? await client.reportPlaybackStarted(plan)
            nextPlayer.play()
        } catch {
            errorMessage = error.localizedDescription
        }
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

    private var trackMenu: some View {
        Menu {
                if let playbackPlan, !playbackPlan.audioTracks.isEmpty {
                    Menu("Audio") {
                        ForEach(playbackPlan.audioTracks) { track in
                            Button {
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
            Label("Audio & Subtitles", systemImage: "text.bubble")
                .font(.headline)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trackMenuButton")
    }

    private func switchTracks(audioIndex: Int?, subtitleIndex: Int?) async {
        guard let plan = playbackPlan, let player else { return }
        let currentTicks = Int64(player.currentTime().seconds * 10_000_000)
        if !AppState.isFixtureMode {
            try? await client.reportPlaybackStopped(plan, positionTicks: currentTicks)
        }
        selectedAudioIndex = audioIndex
        selectedSubtitleIndex = subtitleIndex
        playbackPlan = nil
        await preparePlayback(
            audioStreamIndex: audioIndex,
            subtitleStreamIndex: subtitleIndex,
            startTimeTicks: currentTicks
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
    }

    private func stopPlayback() {
        remoteControls.stop()
        player?.pause()
        if let progressObserver, let player {
            player.removeTimeObserver(progressObserver)
        }
        progressObserver = nil
        guard let playbackPlan else {
            player = nil
            return
        }
        let positionTicks = Int64((player?.currentTime().seconds ?? 0) * 10_000_000)
        if !AppState.isFixtureMode {
            Task {
                try? await client.reportPlaybackStopped(
                    playbackPlan,
                    positionTicks: positionTicks
                )
            }
        }
        self.playbackPlan = nil
        self.player = nil
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
        try session.setActive(true)
    }
}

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
        plan: PlaybackPlan,
        artworkURL: URL?
    ) {
        stop()
        self.player = player
        duration = item.runTimeTicks.map { Double($0) / 10_000_000 }
        configureCommands()
        update(player: player)

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.name,
            MPMediaItemPropertyMediaType: MPMediaType.movie.rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1
        ]
        if let episode = item.episodeLabel {
            info[MPMediaItemPropertyArtist] = episode
        }
        if let duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadArtwork(from: artworkURL)
    }

    func update(player: AVPlayer) {
        let center = MPNowPlayingInfoCenter.default()
        var info = center.nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(player.currentTime().seconds, 0)
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.timeControlStatus == .playing ? 1 : 0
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
        add(center.skipBackwardCommand, interval: 30) { [weak self] in
            self?.seek(by: -30)
        }
        add(center.skipForwardCommand, interval: 30) { [weak self] in
            self?.seek(by: 30)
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

    private func loadArtwork(from url: URL?) {
        guard let url else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else {
                return
            }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }
}
