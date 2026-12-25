import SwiftUI

/// Speed, quality, audio, and subtitle choices.
struct PlaybackOptionsMenu: View {
    let controller: PlaybackController

    var body: some View {
        Menu {
                Menu("Playback Speed") {
                    ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { speed in
                        Button {
                            controller.updatePlaybackSpeed(speed)
                        } label: {
                            if controller.playbackSpeed == speed {
                                Label(speedLabel(speed), systemImage: "checkmark")
                            } else {
                                Text(speedLabel(speed))
                            }
                        }
                        .accessibilityIdentifier("playbackSpeedMenu")
                        .accessibilityIdentifier("speed-\(speed)")
                    }
                }

                Menu("Video Quality") {
                    ForEach(VideoQuality.allCases) { quality in
                        Button {
                            Task { await controller.updateVideoQuality(quality) }
                        } label: {
                            if controller.videoQuality == quality {
                                Label(quality.title, systemImage: "checkmark")
                            } else {
                                Text(quality.title)
                            }
                        }
                        .accessibilityIdentifier("video-quality-\(quality.rawValue)")
                    }
                }

                Menu("Subtitle Style") {
                    ForEach(SubtitleAppearance.allCases) { appearance in
                        Button {
                            controller.updateSubtitleAppearance(appearance)
                        } label: {
                            if controller.subtitleAppearance == appearance {
                                Label(appearance.title, systemImage: "checkmark")
                            } else {
                                Text(appearance.title)
                            }
                        }
                        .accessibilityIdentifier("subtitleAppearanceMenu")
                        .accessibilityIdentifier("subtitle-appearance-\(appearance.rawValue)")
                    }
                }

                if let playbackPlan = controller.playbackPlan, !playbackPlan.audioTracks.isEmpty {
                    Menu("Audio") {
                        ForEach(playbackPlan.audioTracks) { track in
                            Button {
                                Task { await controller.chooseAudio(track) }
                            } label: {
                                if controller.selectedAudioIndex == track.index {
                                    Label(track.name, systemImage: "checkmark")
                                } else {
                                    Text(track.name)
                                }
                            }
                            .accessibilityIdentifier("audio-track-\(track.index)")
                        }
                    }
                }

                if let playbackPlan = controller.playbackPlan, !playbackPlan.subtitleTracks.isEmpty {
                    Menu("Subtitles") {
                        Button {
                            Task { await controller.chooseSubtitles(nil) }
                        } label: {
                            if controller.selectedSubtitleIndex == -1 || controller.selectedSubtitleIndex == nil {
                                Label("Off", systemImage: "checkmark")
                            } else {
                                Text("Off")
                            }
                        }
                        .accessibilityIdentifier("subtitle-track-off")

                        ForEach(playbackPlan.subtitleTracks) { track in
                            Button {
                                Task { await controller.chooseSubtitles(track) }
                            } label: {
                                if controller.selectedSubtitleIndex == track.index {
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
            Label("Playback Options", systemImage: "slider.horizontal.3")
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
        .accessibilityIdentifier("trackMenuButton")
    }

    private func speedLabel(_ speed: Float) -> String {
        let number = speed == 1 ? "1" : String(format: "%.2g", speed)
        return "\(number)×"
    }
}
