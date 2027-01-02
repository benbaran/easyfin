import CinewispCore

/// Titles that the library keeps in several files. They play one after the other, like a single video.
extension PlaybackController {
    /// The files of the current title, or nothing if it's in one piece.
    var parts: [JellyfinItem] { queue.currentParts.map { playlist[$0] } }

    func playPart(_ part: JellyfinItem) async {
        guard let index = queue.currentParts.first(where: { playlist[$0].id == part.id }) else { return }
        await playMusicTrack(at: index)
    }

    /// Asks for the files of the current title, if the queue doesn't have them yet, and moves to the one where someone stopped.
    /// - Throws: `CancellationError` if something else opens meanwhile.
    func findParts(fromBeginning: Bool) async throws {
        let title = item, generation = preparationGeneration
        guard title.isSplit || (title.part != nil && queue.currentParts.count == 1) else { return }
        let parts = try await opener.parts(of: title, from: client)
        guard generation == preparationGeneration else { throw CancellationError() }
        let place = if title.part != nil {
            // Someone chose just this one.
            parts.firstIndex { $0.id == title.id } ?? 0
        } else {
            fromBeginning ? 0 : JellyfinItem.partToPlay(in: parts)
        }
        queue.split(into: parts, startingAt: place)
    }
}
