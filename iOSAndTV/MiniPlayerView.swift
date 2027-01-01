import SwiftUI

#if os(iOS)
/// Keeps music, or a video on a TV, within reach while the person browses.
struct MiniPlayerView: View {
    @Environment(AppState.self) private var appState
    let controller: PlaybackController

    var body: some View {
        HStack(spacing: Style.tightSpacing) {
            Button {
                appState.nowPlaying.showPlayer()
            } label: {
                HStack(spacing: Style.spacing) {
                    AuthenticatedArtworkImage(client: controller.client, item: controller.item, maxWidth: 200)
                        .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
                        .background(Style.artworkBackground)
                        .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
                    VStack(alignment: .leading) {
                        Text(controller.item.name)
                            .font(.subheadline.weight(.semibold))
                        if let detail {
                            Text(detail)
                                .accessibilityLabel(spokenDetail ?? detail)
                                .font(.caption)
                                .foregroundStyle(Style.detail)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint(controller.isMusic ? "Opens the music player" : "Opens the video player")
            .accessibilityIdentifier("mini-player")
            Button {
                controller.togglePlayback()
            } label: {
                Label(
                    controller.isPlaying ? "Pause" : "Play",
                    systemImage: controller.isPlaying ? "pause.fill" : "play.fill"
                )
                .tapTarget()
            }
            .disabled(controller.player == nil)
            .accessibilityIdentifier("mini-player-play-pause")
            Button {
                appState.nowPlaying.finishPlayback()
            } label: {
                Label(controller.isMusic ? "Stop Music" : "Stop Video", systemImage: "xmark")
                    .tapTarget()
            }
            .accessibilityIdentifier("mini-player-stop")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .modifier(MiniPlayerBackground())
        // The controls stay the same size so they always fit; the full player follows the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onChange(of: controller.isOnTelevision) { _, isOnTelevision in
            // Otherwise the video would go on here without a picture.
            if !controller.isMusic, !isOnTelevision, controller.isPlaying {
                controller.togglePlayback()
            }
        }
        .onChange(of: needsPlayer) { _, needsPlayer in
            if needsPlayer {
                appState.nowPlaying.showPlayer()
            }
        }
    }

    private var spokenDetail: String? { detail == controller.item.episodeLabel ? controller.item.spokenEpisodeLabel : detail }

    private var detail: String? {
        guard !controller.isMusic else { return controller.item.nowPlayingArtist }
        return controller.isOnTelevision ? "On \(controller.televisionName ?? "your TV")" : controller.item.episodeLabel
    }

    /// Only the full player counts down to the next episode, and explains problems.
    private var needsPlayer: Bool {
        !controller.isMusic && (controller.autoplayEpisode != nil || controller.errorMessage != nil)
    }
}

/// The system draws its own shape around a player attached to the tab bar.
private struct MiniPlayerBackground: ViewModifier {
    func body(content: Content) -> some View {
        if MiniPlayerView.isAttachedToTabBar {
            content
                .padding(.horizontal, Style.spacing)
        } else {
            content
                .padding(Style.tightSpacing)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
                .padding(.horizontal, Style.spacing)
                .padding(.bottom, Style.tightSpacing * 2)
        }
    }
}

extension MiniPlayerView {
    /// Recent systems have a place for this next to the tab bar, as in Apple's Music app.
    static var isAttachedToTabBar: Bool {
#if compiler(>=6.2.1)
        if #available(iOS 26.1, *) {
            return true
        }
#endif
        return false
    }
}
#endif

extension View {
    /// Attaches the mini player to the tab bar where the system supports it.
    @ViewBuilder
    func systemMiniPlayer(for appState: AppState) -> some View {
#if os(iOS) && compiler(>=6.2.1)
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: appState.nowPlaying.minimizedPlayback != nil) {
                if let controller = appState.nowPlaying.minimizedPlayback {
                    MiniPlayerView(controller: controller)
                }
            }
        } else {
            self
        }
#else
        self
#endif
    }

    /// Shows the mini player above the tab bar while something plays. Closing the player on Apple TV stops music instead.
    func miniPlayer(for appState: AppState) -> some View {
#if os(iOS)
        safeAreaInset(edge: .bottom, spacing: 0) {
            if !MiniPlayerView.isAttachedToTabBar, let controller = appState.nowPlaying.minimizedPlayback {
                MiniPlayerView(controller: controller)
            }
        }
#else
        self
#endif
    }
}
