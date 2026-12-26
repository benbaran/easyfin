import SwiftUI

/// Now playing for music: artwork, controls, and the queue.
struct MusicPlayerView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(tvOS)
    @FocusState private var isPlayFocused: Bool
#endif
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    let controller: PlaybackController

    var body: some View {
        content
#if os(tvOS)
            // White text would disappear on a highlighted button, which is white too.
            .defaultFocus($isPlayFocused, true)
#else
            .foregroundStyle(.white)
#endif
    }

    @ViewBuilder
    private var content: some View {
        if isWide {
            HStack(spacing: Style.sectionSpacing * 2) {
                nowPlaying
                    .frame(maxWidth: .infinity)
                ScrollView {
                    queue
                        .padding(.vertical)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Style.sectionSpacing)
        } else {
            ScrollView {
                VStack(spacing: Style.sectionSpacing) {
                    nowPlaying
                    queue
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Whether the queue fits beside the song that's playing.
    private var isWide: Bool {
#if os(tvOS)
        true
#else
        horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
#endif
    }

    private var nowPlaying: some View {
        VStack(spacing: Style.sectionSpacing) {
            AuthenticatedArtworkImage(client: controller.client, item: controller.item, maxWidth: 800)
                .frame(width: artworkSize, height: artworkSize)
                .background(Style.artworkBackground)
                .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
                .accessibilityHidden(true)
            VStack(spacing: Style.tightSpacing) {
                Text(controller.item.name)
                    .font(.title2.bold())
                    .accessibilityIdentifier("music-now-playing")
                if let artists = controller.item.artists, !artists.isEmpty {
                    Text(artists.joined(separator: ", "))
                }
                if let album = controller.item.album {
                    Text(album)
                        .foregroundStyle(Style.detail)
                }
                if AppState.samples != nil {
                    Text("Demo playback")
                        .foregroundStyle(Style.detail)
                }
            }
            HStack(spacing: Style.sectionSpacing) {
                Button {
                    Task { await controller.playPrevious() }
                } label: {
                    Label("Previous", systemImage: "backward.end.fill")
                        .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                }
                .disabled(!controller.canPlayPrevious || controller.isAdvancingPlaylist)
                .accessibilityIdentifier("music-previous")
                Button {
                    controller.togglePlayback()
                } label: {
                    Label(controller.isPlaying ? "Pause" : "Play", systemImage: controller.isPlaying ? "pause.fill" : "play.fill")
                        .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                }
                .accessibilityIdentifier("music-play-pause")
#if os(tvOS)
                .focused($isPlayFocused)
#endif
                Button {
                    Task { await controller.playNext() }
                } label: {
                    Label("Next", systemImage: "forward.end.fill")
                        .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                }
                .disabled(!controller.canPlayNext || controller.isAdvancingPlaylist)
                .accessibilityIdentifier("music-next")
            }
            .quietButton()
            .labelStyle(.iconOnly)
            .font(.title3)
            ViewThatFits(in: .horizontal) {
                options
                options.labelStyle(.iconOnly)
            }
        }
#if os(tvOS)
        .focusSection()
#endif
        .multilineTextAlignment(.center)
    }

    private var queue: some View {
        // Lazy, because a whole library can be waiting to play.
        LazyVStack(alignment: .leading, spacing: Style.queueSpacing) {
            SectionTitle("Up Next")
            ForEach(Array(controller.playlist.enumerated()), id: \.offset) { index, track in
                Button {
                    Task { await controller.playMusicTrack(at: index) }
                } label: {
                    queueRowLayout {
                        Text(track.name)
                            // The current song can't be chosen, but shouldn't look faded.
                            .foregroundStyle(
                                index == controller.currentPlaylistIndex ? AnyShapeStyle(.white) : AnyShapeStyle(.foreground)
                            )
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if index == controller.currentPlaylistIndex {
                            Text("Playing")
                                .foregroundStyle(Style.detail)
                        }
                    }
                    .frame(minHeight: Style.iconButtonSize)
                }
                .disabled(controller.isAdvancingPlaylist || index == controller.currentPlaylistIndex)
                .accessibilityIdentifier("music-queue-\(index)")
            }
        }
        .frame(maxWidth: Style.readableWidth)
#if os(tvOS)
        .focusSection()
#endif
    }

    private var options: some View {
        HStack(spacing: Style.spacing) {
            Button {
                controller.setShuffled(!controller.isShuffled)
            } label: {
                optionLabel("Shuffle", systemImage: "shuffle", choice: controller.isShuffled ? "On" : nil)
            }
            .modifier(OptionStyle(isOn: controller.isShuffled))
            .accessibilityValue(controller.isShuffled ? "On" : "Off")
            .accessibilityIdentifier("music-shuffle")
            Menu {
                ForEach(RepeatMode.allCases) { mode in
                    ChoiceButton(title: mode.title, isSelected: controller.repeatMode == mode) {
                        controller.setRepeatMode(mode)
                    }
                    .accessibilityIdentifier("repeat-\(mode.rawValue)")
                }
            } label: {
                optionLabel(
                    "Repeat",
                    systemImage: controller.repeatMode == .one ? "repeat.1" : "repeat",
                    choice: controller.repeatMode == .off ? nil : controller.repeatMode.title
                )
            }
            .modifier(OptionStyle(isOn: controller.repeatMode != .off))
            .accessibilityValue(controller.repeatMode.title)
            .accessibilityIdentifier("music-repeat")
            Menu {
                SleepTimerChoices(controller: controller)
            } label: {
                optionLabel(
                    "Sleep",
                    systemImage: "moon.zzz",
                    choice: controller.sleepTimer == .off ? nil : controller.sleepTimer.title(for: controller.item)
                )
            }
            .modifier(OptionStyle(isOn: controller.sleepTimer != .off))
            .accessibilityLabel("Sleep Timer")
            .accessibilityValue(controller.sleepTimer.title(for: controller.item))
            .accessibilityIdentifier("music-sleep")
        }
        .menuOrder(.fixed)
        .font(.subheadline)
    }

    /// - Parameter choice: What's turned on. Apple TV spells it out instead of using color.
    private func optionLabel(_ title: String, systemImage: String, choice: String?) -> some View {
#if os(tvOS)
        let title = choice.map { "\(title): \($0)" } ?? title
#endif
        return Label(title, systemImage: systemImage)
            .lineLimit(1)
            .frame(minHeight: Style.buttonHeight)
    }

    /// Very large text needs the whole width for the song's name.
    private var queueRowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
    }

    /// Leaves room for the controls when text is very large.
    private var artworkSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 160 : isWide ? 360 : 240
    }
}

/// Fills an option that's turned on. Apple TV spells it out instead, because it fills whichever button is highlighted.
private struct OptionStyle: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
#if os(tvOS)
        content.quietButton()
#else
        if isOn {
            content.prominentButton()
        } else {
            content.quietButton()
        }
#endif
    }
}
