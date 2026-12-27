import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var controller: PlaybackController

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
                    TelevisionPlayerView(player: player, controller: controller)
                        .ignoresSafeArea()
                        // The full-screen player would otherwise take focus from the countdown's buttons.
                        .disabled(controller.autoplayEpisode != nil)
                        .overlay {
                            PlaybackWaitView(controller: controller)
                                .belowPlayerCenter()
                                .allowsHitTesting(false)
                        }
#endif
                }
            } else {
                WaitingScreen(controller: controller)
            }
        }
#if os(tvOS)
        // The system's player handles the remote for videos.
        .onPlayPauseCommand(perform: musicPlayPause)
        .onExitCommand { dismiss() }
#endif
        .task {
            // Music may already be playing when its screen opens again.
            guard controller.player == nil else { return }
            // Music goes on when its screen closes, even before it started. Closing a video ends this another way.
            await Task { await controller.prepare() }.value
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
        .overlay(alignment: .bottomTrailing) {
            if let episode = controller.autoplayEpisode {
                NextEpisodeCountdown(controller: controller, episode: episode)
                .padding(Style.panelPadding)
            }
        }
#endif
        .popup(isPresented: $controller.isFindingSubtitles) {
            FindSubtitlesView(controller: controller)
        }
        // Players are always dark, whatever the device uses elsewhere.
        .environment(\.colorScheme, .dark)
    }

#if os(tvOS)
    private var musicPlayPause: (() -> Void)? {
        guard controller.isMusic else { return nil }
        return { controller.togglePlayback() }
    }
#else
    private var topControls: some View {
        HStack(spacing: Style.spacing) {
            Button {
                dismiss()
            } label: {
                Label("Close player", systemImage: controller.isMusic ? "chevron.down" : "xmark")
                    .floatingControl()
            }
            .buttonStyle(.plain)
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
#endif

    private func playbackError(_ message: String) -> some View {
        MessageView(controller.errorTitle, systemImage: "exclamationmark.triangle", message: message) {
            Button {
                Task { await controller.prepare() }
            } label: {
                Text("Try Again").actionLabel()
            }
            .prominentButton()
            if controller.offersLowerQuality {
                LowerQualityButton(controller: controller, fillsMessage: true)
            }
            if controller.problem == .partMissing {
                Button {
                    Task { await controller.skipAhead() }
                } label: {
                    Text("Skip Ahead").actionLabel()
                }
                .quietButton()
            }
#if os(tvOS)
            // iPhone and iPad have one in the corner.
            Button {
                dismiss()
            } label: {
                Text("Close").actionLabel()
            }
            .quietButton()
#endif
        }
    }
}

/// Before there's a player. The words appear after a moment, so a video that starts quickly doesn't flash them.
private struct WaitingScreen: View {
    let controller: PlaybackController

    var body: some View {
        ZStack {
            ProgressView()
#if os(iOS)
                .controlSize(.large)
#endif
                .tint(.white)
                .accessibilityLabel(controller.isMusic ? "Getting your music ready" : "Getting your video ready")
            PlaybackWaitView(controller: controller)
                .belowPlayerCenter()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Leaves the middle of the screen to the spinner or the play button.
    func belowPlayerCenter() -> some View {
        frame(maxWidth: .infinity)
            .alignmentGuide(VerticalAlignment.center) { $0[.top] - Style.playButtonSize / 2 - Style.tightSpacing }
    }
}

/// Continues with the next episode after a countdown, or asks first when nobody has touched anything for a while.
private struct NextEpisodeCountdown: View {
    let controller: PlaybackController
    let episode: JellyfinItem

    var body: some View {
        AutoplayCountdownView(episode: episode, asksFirst: controller.asksIfStillWatching) {
            Task { await controller.playNextEpisode() }
        } onCountdownEnd: {
            Task { await controller.playNextEpisode(isUnattended: true) }
        } onCancel: {
            controller.cancelAutoplay()
        }
    }
}

#if os(iOS)
/// What to do next: skip an introduction or recap, or continue with the next episode.
struct PlaybackPrompts: View {
    let controller: PlaybackController

    var body: some View {
        if let episode = controller.autoplayEpisode {
            NextEpisodeCountdown(controller: controller, episode: episode)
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
#endif
