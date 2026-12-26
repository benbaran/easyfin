import SwiftUI

enum PlaybackSpeed {
    static let choices: [Float] = [0.75, 1, 1.25, 1.5, 2]

    static func title(_ speed: Float) -> String {
        let number = speed == 1 ? "1" : String(format: "%.2g", speed)
        return "\(number)×"
    }
}

#if os(iOS)
/// Speed and quality choices.
struct PlaybackOptionsMenu: View {
    let controller: PlaybackController
    let showsName: Bool

    var body: some View {
        Menu {
            Menu("Playback Speed") {
                ForEach(PlaybackSpeed.choices, id: \.self) { speed in
                    ChoiceButton(title: PlaybackSpeed.title(speed), isSelected: controller.playbackSpeed == speed) {
                        controller.updatePlaybackSpeed(speed)
                    }
                    .accessibilityIdentifier("speed-\(speed)")
                }
            }
            Menu("Sleep Timer") {
                SleepTimerChoices(controller: controller)
            }
            Menu("Video Quality") {
                ForEach(VideoQuality.allCases) { quality in
                    ChoiceButton(title: quality.title, isSelected: controller.videoQuality == quality) {
                        Task { await controller.updateVideoQuality(quality) }
                    }
                    .accessibilityIdentifier("video-quality-\(quality.rawValue)")
                }
            }
        } label: {
            Label("Options", systemImage: "gearshape")
                .playerControl(showsName: showsName)
        }
        .accessibilityLabel("Playback Options")
        .accessibilityIdentifier("trackMenuButton")
    }
}

#endif

/// One choice in a menu, with a checkmark when it's the current one.
struct ChoiceButton: View {
    let title: String
    var detail: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isSelected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
            if let detail {
                Text(detail)
            }
        }
    }
}

#if os(iOS)
struct AudioChoices: View {
    let controller: PlaybackController

    var body: some View {
        ForEach(controller.playbackPlan?.audioTracks ?? []) { track in
            ChoiceButton(title: track.name, isSelected: controller.selectedAudioIndex == track.index) {
                Task { await controller.chooseAudio(track) }
            }
            .accessibilityIdentifier("audio-track-\(track.index)")
        }
    }
}

struct SubtitleChoices: View {
    let controller: PlaybackController

    var body: some View {
        ChoiceButton(title: "Off", isSelected: (controller.selectedSubtitleIndex ?? -1) == -1) {
            Task { await controller.chooseSubtitles(nil) }
        }
        .accessibilityIdentifier("subtitle-track-off")
        ForEach(controller.playbackPlan?.subtitleTracks ?? []) { track in
            ChoiceButton(title: track.name, isSelected: controller.selectedSubtitleIndex == track.index) {
                Task { await controller.chooseSubtitles(track) }
            }
            .accessibilityIdentifier("subtitle-track-\(track.index)")
        }
    }
}

struct SubtitleStyleMenu: View {
    let controller: PlaybackController

    var body: some View {
        Menu("Subtitle Style") {
            ForEach(SubtitleAppearance.allCases) { appearance in
                ChoiceButton(title: appearance.title, isSelected: controller.subtitleAppearance == appearance) {
                    controller.updateSubtitleAppearance(appearance)
                }
                .accessibilityIdentifier("subtitle-appearance-\(appearance.rawValue)")
            }
        }
    }
}
#endif
