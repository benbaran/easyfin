import AVFoundation
import AVKit
import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var playbackPlan: PlaybackPlan?
    @State private var errorMessage: String?
    @State private var progressObserver: Any?
    @State private var selectedAudioIndex: Int?
    @State private var selectedSubtitleIndex: Int?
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
                    VideoPlayer(player: player)
                        .ignoresSafeArea()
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
            if let playbackPlan, !playbackPlan.audioTracks.isEmpty || !playbackPlan.subtitleTracks.isEmpty {
                trackMenu
                    .padding(24)
            }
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
}
