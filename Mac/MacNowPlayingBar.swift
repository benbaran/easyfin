import CinewispCore
import SwiftUI

/// Music, or a video on a TV, along the bottom of the window while someone browses.
struct MacNowPlayingBar: View {
    @Environment(AppState.self) private var appState
    @State private var scrubSeconds: Double?
    @State private var isShowingQueue = false
    @State private var isShowingLyrics = false
    let controller: PlaybackController

    var body: some View {
        HStack(spacing: Style.groupSpacing) {
            title
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                transport
                if let message = controller.errorMessage {
                    Text(message)
                        .lineLimit(1)
                        .help(message)
                } else if controller.duration > 0 {
                    timeline
                }
            }
            .frame(maxWidth: Style.readableWidth)
            others
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Style.margin)
        .padding(.vertical, Style.tightSpacing * 2)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .onWindowEvents(.keyDown) { event, window in
            guard event.isPlainSpace, !window.needsSpace else { return false }
            // Holding the key down does it once.
            if !event.isARepeat, controller.player != nil {
                controller.togglePlayback()
            }
            return true
        }
        .task(id: ObjectIdentifier(controller)) {
            guard controller.isMusic, controller.player == nil else { return }
            // Music goes on when the window closes, even before it started.
            await Task { await controller.prepare() }.value
        }
        .onChange(of: controller.isOnTelevision) { _, isOnTelevision in
            // Otherwise the video would go on here without a picture.
            if !controller.isMusic, !isOnTelevision, controller.isPlaying {
                controller.togglePlayback()
            }
        }
        .onChange(of: needsPlayer) { _, needsPlayer in
            if needsPlayer { appState.nowPlaying.showPlayer() }
        }
    }

    private var title: some View {
        Button {
            if controller.isMusic {
                isShowingQueue.toggle()
            } else {
                appState.nowPlaying.showPlayer()
            }
        } label: {
            HStack(spacing: Style.spacing) {
                AuthenticatedArtworkImage(client: controller.client, item: controller.item, maxWidth: 200)
                    .frame(width: Style.thumbnailSize, height: Style.thumbnailSize)
                    .background(Style.artworkBackground)
                    .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius / 2))
                VStack(alignment: .leading) {
                    Text(controller.item.name)
                        .font(.headline)
                    if let detail {
                        Text(detail)
                            .accessibilityLabel(spokenDetail ?? detail)
                            .foregroundStyle(Style.detail)
                    }
                }
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mini-player")
        .help(controller.isMusic ? "Show what plays next" : "Show the player")
    }

    private var spokenDetail: String? { detail == controller.item.episodeLabel ? controller.item.spokenEpisodeLabel : detail }

    private var detail: String? {
        guard !controller.isMusic else { return controller.item.nowPlayingArtist }
        return controller.isOnTelevision ? "On \(controller.televisionName ?? "your TV")" : controller.item.episodeLabel
    }

    private var transport: some View {
        HStack(spacing: Style.groupSpacing) {
            if controller.isMusic {
                button("Previous", systemImage: "backward.fill") { Task { await controller.playPrevious() } }
                    .disabled(!controller.canPlayPrevious)
            } else {
                button("10 Seconds Back", systemImage: "gobackward.10") { controller.skip(by: -MacPlayerModel.skipSeconds) }
            }
            button(
                controller.isPlaying ? "Pause" : "Play",
                systemImage: controller.isPlaying ? "pause.fill" : "play.fill"
            ) { controller.togglePlayback() }
                .font(.title2)
                .disabled(controller.player == nil)
                .accessibilityIdentifier("mini-player-play-pause")
            if controller.isMusic {
                button("Next", systemImage: "forward.fill") { Task { await controller.playNext() } }
                    .disabled(!controller.canPlayNext)
            } else {
                button("10 Seconds Forward", systemImage: "goforward.10") { controller.skip(by: MacPlayerModel.skipSeconds) }
            }
        }
    }

    private var timeline: some View {
        let seconds = Binding(
            get: { min(scrubSeconds ?? controller.currentPlaybackSeconds, controller.duration) },
            set: { scrubSeconds = $0 }
        )
        return HStack(spacing: Style.tightSpacing * 2) {
            Text(PlaybackTime.text(seconds.wrappedValue))
            Slider(value: seconds, in: 0...controller.duration) {
                Text("Playback position")
            } onEditingChanged: { isEditing in
                guard !isEditing, let scrubSeconds else { return }
                controller.seek(to: scrubSeconds)
                self.scrubSeconds = nil
            }
            .labelsHidden()
            .controlSize(.mini)
            .accessibilityValue(
                "\(SpokenTime.text(seconds: seconds.wrappedValue)) of \(SpokenTime.text(seconds: controller.duration))"
            )
            Text(PlaybackTime.text(controller.duration))
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(Style.detail)
    }

    private var others: some View {
        HStack(spacing: Style.rowSpacing) {
            if controller.isMusic {
                button("Shuffle", systemImage: "shuffle") { controller.setShuffled(!controller.isShuffled) }
                    .opacity(controller.isShuffled ? 1 : 0.5)
                    .accessibilityAddTraits(controller.isShuffled ? .isSelected : [])
                if let lyrics = controller.lyrics {
                    button("Lyrics", systemImage: "quote.bubble") { isShowingLyrics.toggle() }
                        .accessibilityIdentifier("music-lyrics")
                        .popover(isPresented: $isShowingLyrics, arrowEdge: .top) {
                            LyricsView(controller: controller, lyrics: lyrics)
                                .frame(width: Style.popupWidth * 0.8, height: Style.popupHeight)
                        }
                }
                button("Playing Next", systemImage: "list.bullet") { isShowingQueue.toggle() }
                    .popover(isPresented: $isShowingQueue, arrowEdge: .top) { MacQueueView(controller: controller) }
            }
            AirPlayButton(player: controller.player)
                .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
                .help("Play on a TV or speaker")
                .accessibilityLabel("Play on a TV or speaker")
            button(controller.isMusic ? "Stop Music" : "Stop Video", systemImage: "xmark") { appState.nowPlaying.finishPlayback() }
                .accessibilityIdentifier("mini-player-stop")
        }
    }

    private func button(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .tapTarget()
        }
        .help(title)
    }

    /// Only the player counts down to the next episode, and explains problems with a video.
    private var needsPlayer: Bool {
        !controller.isMusic && (controller.autoplayEpisode != nil || controller.errorMessage != nil)
    }
}

private extension NSEvent {
    var isPlainSpace: Bool {
        charactersIgnoringModifiers == " " && modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
    }
}

private extension NSWindow {
    /// Someone is typing, or moves between buttons with the keyboard and presses them with the space bar.
    var needsSpace: Bool {
        firstResponder is NSText || NSApp.isFullKeyboardAccessEnabled && !(firstResponder is NSTableView)
    }
}

/// The songs that play next. A double click plays one, as in other lists on a Mac.
private struct MacQueueView: View {
    let controller: PlaybackController

    var body: some View {
        ScrollViewReader { list in
            List(Array(controller.playlist.enumerated()), id: \.offset) { index, song in
                Button {
                    Task { await controller.playMusicTrack(at: index) }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(song.name)
                                .fontWeight(index == controller.currentPlaylistIndex ? .bold : .regular)
                            if let artist = song.nowPlayingArtist {
                                Text(artist)
                                    .font(.subheadline)
                                    .foregroundStyle(Style.detail)
                            }
                        }
                        Spacer()
                        if index == controller.currentPlaylistIndex {
                            Image(systemName: "speaker.wave.2.fill")
                                .accessibilityLabel("Playing")
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(index)
            }
            .onAppear { list.scrollTo(controller.currentPlaylistIndex, anchor: .center) }
        }
        .frame(width: Style.popupWidth * 0.8, height: Style.popupHeight)
    }
}
