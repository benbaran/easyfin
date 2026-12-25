import SwiftUI

#if os(iOS)
/// Keeps music within reach while the person browses.
struct MiniPlayerView: View {
    @Environment(AppState.self) private var appState
    let controller: PlaybackController

    var body: some View {
        HStack(spacing: 8) {
            Button {
                appState.showPlayer()
            } label: {
                HStack(spacing: 12) {
                    AuthenticatedArtworkImage(client: controller.client, item: controller.item, maxWidth: 200)
                        .frame(width: 44, height: 44)
                        .background(.purple.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading) {
                        Text(controller.item.name)
                            .font(.headline)
                        if let artist = controller.item.nowPlayingArtist {
                            Text(artist)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the music player")
            .accessibilityIdentifier("mini-player")
            Button {
                controller.toggleMusicPlayback()
            } label: {
                Label(
                    controller.isMusicPlaying ? "Pause" : "Play",
                    systemImage: controller.isMusicPlaying ? "pause.fill" : "play.fill"
                )
                .frame(width: 44, height: 44)
            }
            .disabled(controller.player == nil)
            .accessibilityIdentifier("mini-player-play-pause")
            Button {
                appState.stopPlayback()
            } label: {
                Label("Stop music", systemImage: "xmark")
                    .frame(width: 44, height: 44)
            }
            .accessibilityIdentifier("mini-player-stop")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        // The controls stay the same size so they always fit; the full player follows the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
#endif

extension View {
    /// Shows the mini player above the tab bar while music plays. Closing the player on Apple TV stops music instead.
    func miniPlayer(for appState: AppState) -> some View {
#if os(iOS)
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let controller = appState.minimizedMusic {
                MiniPlayerView(controller: controller)
            }
        }
#else
        self
#endif
    }
}
