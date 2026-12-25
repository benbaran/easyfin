import AVKit
import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingTimeline = false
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
                    ZStack {
#if os(iOS)
                        NativePlayerView(player: player)
                            .ignoresSafeArea()
#else
                        NativePlayerView(player: player)
                            .ignoresSafeArea()
                            // The full-screen player would otherwise take focus from the countdown's buttons.
                            .disabled(controller.autoplayEpisode != nil)
#endif
                        if AppState.samples != nil {
                            demoPlaybackOverlay
                        }
                        if controller.isBuffering && AppState.samples == nil {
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
                ProgressView(controller.isMusic ? "Getting your music ready..." : "Getting your video ready...")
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
        .accessibilityHidden(isShowingTimeline)
#if os(iOS)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isShowingTimeline {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close player", systemImage: controller.isMusic ? "chevron.down" : "xmark")
                            .labelStyle(.iconOnly)
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(.thinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(controller.isMusic ? "Music keeps playing" : "")
                    Spacer(minLength: 12)
                    AirPlayButton()
                        .frame(width: 44, height: 44)
                        .background(.thinMaterial, in: Circle())
                        .accessibilityLabel("Choose playback destination")
                        .accessibilityIdentifier("airPlayButton")
                    if controller.hasTimeline {
                        chaptersButton
                    }
                    if !controller.isMusic, controller.playbackPlan != nil {
                        PlaybackOptionsMenu(controller: controller)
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
                    if controller.hasTimeline {
                        chaptersButton
                    }
                    if !controller.isMusic, controller.playbackPlan != nil {
                        PlaybackOptionsMenu(controller: controller)
                    }
                }
                .padding(24)
            }
        }
#endif
        .overlay(alignment: .bottomTrailing) {
            if !isShowingTimeline, !controller.isMusic {
                if let episode = controller.autoplayEpisode {
                    AutoplayCountdownView(episode: episode) {
                        Task { await controller.playNextEpisode() }
                    } onCancel: {
                        controller.cancelAutoplay()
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
                PlaybackTimelineView(controller: controller, isPresented: $isShowingTimeline)
            }
        }
    }

    /// Next Episode and Skip are independent: either can appear without the other.
    private var playbackPrompts: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if controller.shouldPromptForNextEpisode, let nextEpisode = controller.nextEpisode {
                Button {
                    Task { await controller.playNextEpisode() }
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
            if let segment = controller.activeSkipSegment, let title = segment.actionTitle {
                Button {
                    controller.seek(to: Double(segment.endTicks) / 10_000_000)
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

    private func playbackError(_ message: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 56))
            Text(controller.isMusic ? "This song couldn't start" : "This video couldn't start")
                .font(.title2.bold())
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task { await controller.prepare() }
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

    private var demoPlaybackOverlay: some View {
        VStack(spacing: 20) {
            Image(systemName: "play.rectangle.on.rectangle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.white.opacity(0.85))
            Text(controller.item.episodeLabel ?? controller.item.name)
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

#if os(tvOS)
    private func handleRemoteMove(_ direction: MoveCommandDirection) {
        switch direction {
        case .left:
            controller.seek(to: max(0, controller.currentPlaybackSeconds - 10))
        case .right:
            controller.seek(to: controller.currentPlaybackSeconds + 10)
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
