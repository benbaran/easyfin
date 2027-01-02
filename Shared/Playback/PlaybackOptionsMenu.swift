import CinewispCore
import SwiftUI

enum PlaybackSpeed {
    static let choices: [Float] = [0.75, 1, 1.25, 1.5, 2]

    static func title(_ speed: Float) -> String {
        let number = speed == 1 ? "1" : String(format: "%.2g", speed)
        return "\(number)×"
    }
}

enum SubtitleTiming {
    static let choices: [Double] = [-5, -2, -1, -0.5, 0, 0.5, 1, 2, 5]

    static func title(_ delay: Double) -> String {
        guard delay != 0 else { return "On Time" }
        let amount = switch abs(delay) {
        case 0.5: "Half a Second"
        case 1: "1 Second"
        default: "\(Int(abs(delay))) Seconds"
        }
        return "\(amount) \(delay < 0 ? "Earlier" : "Later")"
    }
}

#if !os(tvOS)
/// Speed and quality choices.
struct PlaybackOptionsMenu: View {
    let controller: PlaybackController
    let showsName: Bool

    var body: some View {
        Menu {
            if !controller.parts.isEmpty {
                Menu("Part") {
                    PartChoices(controller: controller)
                }
            }
            Menu("Playback Speed") {
                SpeedChoices(controller: controller)
            }
            Menu("Sleep Timer") {
                SleepTimerChoices(controller: controller)
            }
            // A download is already here as it is.
            if !controller.isLocal {
                Menu("Video Quality") {
                    QualityChoices(controller: controller)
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

#if !os(tvOS)
/// For a title that the library keeps in several files.
struct PartChoices: View {
    let controller: PlaybackController

    var body: some View {
        ForEach(controller.parts) { part in
            ChoiceButton(title: "Part \(part.part?.number ?? 1)", isSelected: part.id == controller.item.id) {
                Task { await controller.playPart(part) }
            }
            .accessibilityIdentifier("part-\(part.part?.number ?? 1)")
        }
    }
}

struct SpeedChoices: View {
    let controller: PlaybackController

    var body: some View {
        ForEach(PlaybackSpeed.choices, id: \.self) { speed in
            ChoiceButton(title: PlaybackSpeed.title(speed), isSelected: controller.playbackSpeed == speed) {
                controller.updatePlaybackSpeed(speed)
            }
            .accessibilityIdentifier("speed-\(speed)")
        }
    }
}

struct QualityChoices: View {
    let controller: PlaybackController

    var body: some View {
        ForEach(VideoQuality.allCases) { quality in
            ChoiceButton(title: quality.title, isSelected: controller.videoQuality == quality) {
                Task { await controller.updateVideoQuality(quality) }
            }
            .accessibilityIdentifier("video-quality-\(quality.rawValue)")
        }
    }
}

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

/// Everything about subtitles: which ones, how they look, when they show, and finding others.
struct SubtitlesMenu: View {
    let controller: PlaybackController
    /// A TV chooses the size itself.
    let changesSize: Bool

    var body: some View {
        if controller.playbackPlan?.subtitleTracks.isEmpty == false {
            SubtitleChoices(controller: controller)
            if changesSize || controller.canMoveSubtitles || controller.canFindSubtitles {
                Divider()
            }
            if changesSize {
                SubtitleStyleMenu(controller: controller)
            }
        }
        if controller.canMoveSubtitles {
            Menu("Subtitle Timing") {
                ForEach(SubtitleTiming.choices, id: \.self) { delay in
                    ChoiceButton(title: SubtitleTiming.title(delay), isSelected: controller.subtitleDelay == delay) {
                        Task { await controller.updateSubtitleDelay(delay) }
                    }
                    .accessibilityIdentifier("subtitle-delay-\(delay)")
                }
            }
        }
        if controller.canFindSubtitles {
            Button("Find Subtitles…") { controller.isFindingSubtitles = true }
                .accessibilityIdentifier("findSubtitlesButton")
        }
    }
}

struct SubtitleStyleMenu: View {
    let controller: PlaybackController

    var body: some View {
        Menu("Subtitle Size") {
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
