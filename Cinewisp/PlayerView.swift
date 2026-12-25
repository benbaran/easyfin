import AVKit
import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
#if os(tvOS)
    @State private var isShowingTimeline = false
#endif
    let controller: PlaybackController

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let errorMessage = controller.errorMessage {
                playbackError(errorMessage)
            } else if let player = controller.player {
                if controller.isMusic {
                    MusicPlayerView(controller: controller)
                } else {
#if os(iOS)
                    VideoPlayerView(controller: controller) { dismiss() }
#else
                    televisionVideo(player)
#endif
                }
            } else {
                ProgressView(controller.isMusic ? "Getting your music ready…" : "Getting your video ready…")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
        }
#if os(tvOS)
        .onPlayPauseCommand(perform: controller.togglePlayback)
        .videoMoveCommands(
            enabled: !controller.isMusic && !isShowingTimeline && controller.autoplayEpisode == nil,
            perform: handleRemoteMove
        )
        .onExitCommand(perform: handleExitCommand)
#endif
        .task {
            // Music may already be playing when its screen opens again.
            guard controller.player == nil else { return }
            await controller.prepare()
        }
#if os(iOS)
        .safeAreaInset(edge: .top, spacing: 0) {
            // A video has its own controls once it's ready.
            if controller.isMusic || controller.errorMessage != nil || controller.player == nil {
                topControls
                    .foregroundStyle(.white)
                    .padding(.horizontal)
                    .padding(.vertical, Style.tightSpacing)
            }
        }
#else
        .accessibilityHidden(isShowingTimeline)
        .overlay(alignment: .topTrailing) {
            if !isShowingTimeline {
                HStack(spacing: Style.cardSpacing) {
                    if controller.hasTimeline {
                        chaptersButton
                    }
                    if !controller.isMusic, controller.playbackPlan != nil {
                        PlaybackOptionsMenu(controller: controller, showsName: true)
                    }
                }
                .padding(Style.panelPadding)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !isShowingTimeline, !controller.isMusic {
                PlaybackPrompts(controller: controller)
                    .padding(.horizontal)
                    .padding(.bottom, Style.playerBottomSpacing)
            }
        }
        .overlay {
            if isShowingTimeline {
                PlaybackTimelineView(controller: controller, isPresented: $isShowingTimeline)
            }
        }
#endif
        // Players are always dark, whatever the device uses elsewhere.
        .environment(\.colorScheme, .dark)
    }

#if os(iOS)
    private var topControls: some View {
        HStack(spacing: Style.spacing) {
            Button {
                dismiss()
            } label: {
                Label("Close player", systemImage: controller.isMusic ? "chevron.down" : "xmark")
                    .floatingControl()
            }
            .floatingButton()
            .accessibilityHint(controller.isMusic ? "Music keeps playing" : "")
            Spacer(minLength: 0)
            if controller.isMusic {
                AirPlayButton()
                    .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
                    .background(.regularMaterial, in: Circle())
                    .accessibilityLabel("Choose playback destination")
                    .accessibilityIdentifier("airPlayButton")
            }
        }
    }
#else
    private func televisionVideo(_ player: AVPlayer) -> some View {
        ZStack {
            NativePlayerView(player: player)
                .ignoresSafeArea()
                // The full-screen player would otherwise take focus from the countdown's buttons.
                .disabled(controller.autoplayEpisode != nil)
            if AppState.samples != nil {
                demoPlaybackOverlay
            }
            if controller.isBuffering && AppState.samples == nil {
                VStack(spacing: Style.spacing) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("Getting the video ready…")
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .padding(Style.panelPadding)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
            }
        }
    }

    private var chaptersButton: some View {
        Button {
            isShowingTimeline = true
        } label: {
            Label("Chapters", systemImage: "list.bullet.rectangle")
                .floatingControl(showsName: true)
        }
        .floatingButton()
        .accessibilityIdentifier("chaptersButton")
    }

    private var demoPlaybackOverlay: some View {
        VStack(spacing: Style.tightSpacing) {
            Text(controller.item.episodeLabel ?? controller.item.name)
                .font(.title2.bold())
            Text("Demo playback")
                .foregroundStyle(Style.detail)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Style.artworkBackground)
    }
#endif

    private func playbackError(_ message: String) -> some View {
        ContentUnavailableView {
            Label(
                controller.isMusic ? "This song couldn't start" : "This video couldn't start",
                systemImage: "exclamationmark.triangle"
            )
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") {
                Task { await controller.prepare() }
            }
            .prominentButton()
            Button("Close") {
                dismiss()
            }
            .buttonStyle(.bordered)
        }
    }

#if os(tvOS)
    private func handleRemoteMove(_ direction: MoveCommandDirection) {
        switch direction {
        case .left:
            controller.skip(by: -10)
        case .right:
            controller.skip(by: 10)
        case .up:
            if controller.hasTimeline {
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

private struct NativePlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.appliesPreferredDisplayCriteriaAutomatically = true
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.player = player
    }
}
#endif

/// What to do next: skip an introduction or recap, or continue with the next episode.
struct PlaybackPrompts: View {
    let controller: PlaybackController

    var body: some View {
        if let episode = controller.autoplayEpisode {
            AutoplayCountdownView(episode: episode) {
                Task { await controller.playNextEpisode() }
            } onCancel: {
                controller.cancelAutoplay()
            }
        } else {
            buttons
        }
    }

    /// Next Episode and Skip are independent: either can appear without the other.
    private var buttons: some View {
        VStack(alignment: .trailing, spacing: Style.spacing) {
            if controller.shouldPromptForNextEpisode, let nextEpisode = controller.nextEpisode {
                Button {
                    Task { await controller.playNextEpisode() }
                } label: {
                    VStack(alignment: .leading, spacing: Style.tightSpacing) {
                        Text("Next Episode")
                            .font(.caption)
                        Text(nextEpisode.name)
                            .font(.headline)
                    }
                }
                .accessibilityIdentifier("nextEpisodeButton")
            }
            if let segment = controller.activeSkipSegment, let title = segment.actionTitle {
                Button {
                    controller.seek(to: Double(segment.endTicks) / 10_000_000)
                } label: {
                    Label(title, systemImage: "forward.fill")
                        .font(.headline)
                        .frame(minHeight: Style.buttonHeight)
                }
                .accessibilityIdentifier("skipSegmentButton")
            }
        }
        .prominentButton()
    }
}
