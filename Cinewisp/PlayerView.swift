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
                            VStack(spacing: Style.spacing) {
                                ProgressView()
                                    .scaleEffect(1.2)
                                Text("Getting the video ready…")
                                    .font(.headline)
                            }
                            .foregroundStyle(.white)
                            .padding(24)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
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
                HStack(spacing: Style.spacing) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close player", systemImage: controller.isMusic ? "chevron.down" : "xmark")
                            .floatingControl()
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(controller.isMusic ? "Music keeps playing" : "")
                    Spacer(minLength: 12)
                    AirPlayButton()
                        .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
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
                HStack(spacing: Style.spacing) {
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
        // Players are always dark, whatever the device uses elsewhere.
        .environment(\.colorScheme, .dark)
    }

    /// Next Episode and Skip are independent: either can appear without the other.
    private var playbackPrompts: some View {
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
        .padding(.horizontal, 32)
        .padding(.bottom, 80)
    }

    private var chaptersButton: some View {
        Button {
            isShowingTimeline = true
        } label: {
            Label("Chapters", systemImage: "list.bullet.rectangle")
                .floatingControl()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chaptersButton")
    }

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
        view.activeTintColor = UIColor(Style.accent)
        view.tintColor = .white
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif
