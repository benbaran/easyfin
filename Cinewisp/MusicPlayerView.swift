import SwiftUI

/// Now playing for music: artwork, controls, and the queue.
struct MusicPlayerView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let controller: PlaybackController

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                AuthenticatedArtworkImage(client: controller.client, item: controller.item, maxWidth: 800)
                    .frame(width: artworkSize, height: artworkSize)
                    .background(.purple.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .accessibilityHidden(true)
                Text("Now Playing")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(controller.item.name)
                    .font(.title.bold())
                    .accessibilityIdentifier("music-now-playing")
                if let artists = controller.item.artists, !artists.isEmpty {
                    Text(artists.joined(separator: ", "))
                }
                if let album = controller.item.album {
                    Text(album)
                        .foregroundStyle(.secondary)
                }
                if AppState.samples != nil {
                    Text("Demo playback")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 24) {
                    Button {
                        Task { await controller.playMusicTrack(at: controller.currentPlaylistIndex - 1) }
                    } label: {
                        Label("Previous", systemImage: "backward.end.fill")
#if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
#endif
                    }
                    .disabled(controller.currentPlaylistIndex == 0 || controller.isAdvancingPlaylist)
                    .accessibilityIdentifier("music-previous")
                    Button {
                        controller.toggleMusicPlayback()
                    } label: {
                        Label(controller.isMusicPlaying ? "Pause" : "Play", systemImage: controller.isMusicPlaying ? "pause.fill" : "play.fill")
#if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
#endif
                    }
                    .accessibilityIdentifier("music-play-pause")
                    Button {
                        Task { await controller.advancePlaylistIfNeeded() }
                    } label: {
                        Label("Next", systemImage: "forward.end.fill")
#if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
#endif
                    }
                    .disabled(controller.currentPlaylistIndex >= controller.playlist.count - 1 || controller.isAdvancingPlaylist)
                    .accessibilityIdentifier("music-next")
                }
                .buttonStyle(.bordered)
#if os(iOS)
                .labelStyle(.iconOnly)
                .font(.system(size: 22, weight: .semibold))
#endif
                VStack(alignment: .leading, spacing: 12) {
                    Text("Up Next")
                        .font(.headline)
                    ForEach(Array(controller.playlist.enumerated()), id: \.offset) { index, track in
                        Button {
                            Task { await controller.playMusicTrack(at: index) }
                        } label: {
                            HStack {
                                Text(track.name)
                                Spacer()
                                if index == controller.currentPlaylistIndex {
                                    Text("Playing")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(controller.isAdvancingPlaylist || index == controller.currentPlaylistIndex)
                        .accessibilityIdentifier("music-queue-\(index)")
                    }
                }
                .frame(maxWidth: 560)
            }
#if os(iOS)
            .multilineTextAlignment(.center)
            .padding(20)
#else
            .padding(48)
#endif
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
    }

    /// Leaves room for the controls when text is very large.
    private var artworkSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 160 : 240
    }
}
