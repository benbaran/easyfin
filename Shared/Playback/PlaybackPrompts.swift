import CinewispCore
import SwiftUI

extension View {
    /// Leaves the middle of the screen to the spinner or the play button.
    func belowPlayerCenter() -> some View {
        frame(maxWidth: .infinity)
            .alignmentGuide(VerticalAlignment.center) { $0[.top] - Style.playButtonSize / 2 - Style.tightSpacing }
    }
}

/// Continues with the next episode after a countdown, or asks first when nobody has touched anything for a while.
struct NextEpisodeCountdown: View {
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

#if !os(tvOS)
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
                .announces("You can go to the next episode")
                .accessibilityIdentifier("nextEpisodeButton")
            }
            if let segment = controller.activeSkipSegment, let title = segment.actionTitle {
                Button {
                    controller.seek(to: Ticks.seconds(segment.endTicks))
                } label: {
                    Label(title, systemImage: "forward.fill")
                        .font(.headline)
                        .frame(minHeight: Style.buttonHeight)
                }
                .announces("You can \(title.lowercased())")
                .accessibilityIdentifier("skipSegmentButton")
            }
        }
        .prominentButton()
    }
}
#endif
