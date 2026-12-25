import SwiftUI

/// Now playing for music: artwork, controls, and the queue.
struct MusicPlayerView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let controller: PlaybackController

    var body: some View {
        ScrollView {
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
                        Task { await controller.playMusicTrack(at: controller.currentPlaylistIndex - 1) }
                    } label: {
                        Label("Previous", systemImage: "backward.end.fill")
                            .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                    }
                    .disabled(controller.currentPlaylistIndex == 0 || controller.isAdvancingPlaylist)
                    .accessibilityIdentifier("music-previous")
                    Button {
                        controller.toggleMusicPlayback()
                    } label: {
                        Label(controller.isMusicPlaying ? "Pause" : "Play", systemImage: controller.isMusicPlaying ? "pause.fill" : "play.fill")
                            .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                    }
                    .accessibilityIdentifier("music-play-pause")
                    Button {
                        Task { await controller.advancePlaylistIfNeeded() }
                    } label: {
                        Label("Next", systemImage: "forward.end.fill")
                            .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                    }
                    .disabled(controller.currentPlaylistIndex >= controller.playlist.count - 1 || controller.isAdvancingPlaylist)
                    .accessibilityIdentifier("music-next")
                }
                .buttonStyle(.bordered)
                .labelStyle(.iconOnly)
                .font(.title3)
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle("Up Next")
                    ForEach(Array(controller.playlist.enumerated()), id: \.offset) { index, track in
                        Button {
                            Task { await controller.playMusicTrack(at: index) }
                        } label: {
                            queueRowLayout {
                                Text(track.name)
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
            }
#if os(iOS)
            .multilineTextAlignment(.center)
#endif
            .padding()
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
    }

    /// Very large text needs the whole width for the song's name.
    private var queueRowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
    }

    /// Leaves room for the controls when text is very large.
    private var artworkSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 160 : 240
    }
}
