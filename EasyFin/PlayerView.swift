import AVFoundation
import AVKit
import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var playbackPlan: PlaybackPlan?
    @State private var errorMessage: String?
    @State private var progressObserver: Any?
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
                VideoPlayer(player: player)
                    .ignoresSafeArea()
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
        stopPlayback()
        errorMessage = nil
        do {
            let plan = try await client.playbackPlan(for: item)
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
            installProgressObserver(on: nextPlayer)
            try? await client.reportPlaybackStarted(plan)
            nextPlayer.play()
        } catch {
            errorMessage = error.localizedDescription
        }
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
        Task {
            try? await client.reportPlaybackStopped(
                playbackPlan,
                positionTicks: positionTicks
            )
        }
        self.playbackPlan = nil
        self.player = nil
    }
}
