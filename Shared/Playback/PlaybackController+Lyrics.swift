import CinewispCore

/// The words of the current song, if the library has them.
extension PlaybackController {
    func loadLyrics(for song: JellyfinItem) {
        guard lyricsItemID != song.id else { return }
        lyricsItemID = song.id
        lyrics = nil
        Task {
            // Without them, the song plays as well.
            let found = try? await client.lyrics(of: song.id)
            guard lyricsItemID == song.id else { return }
            lyrics = found
        }
    }

    /// The line to highlight. The player tells the time once a second, so a line that's about to begin counts already.
    var currentLyric: Lyrics.Line? { lyrics?.line(at: currentPlaybackSeconds + 0.5) }
}
