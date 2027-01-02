import CinewispCore

/// What was already tried to get a video going, and what to try next. It knows no player, only the rules.
struct PlaybackRecovery {
    /// What matters about the video that broke off.
    struct Situation {
        var isConverted = false
        var isMusic = false
        /// Whether the app corrected the subtitles in its playlists.
        var correctsSubtitles = false
    }

    enum Step: Equatable {
        case openAgain(afterAWhile: Bool)
        case explain
    }

    /// How often the video opened again by itself without getting much further.
    private(set) var attempts = 0
    private(set) var brokeOffSeconds = 0.0
    /// What the library makes new, because the original didn't play.
    private(set) var conversion = PlaybackConversion.asNeeded
    private var searchesForServer = false
    /// Whether the player finds the languages and words of an original by itself. Otherwise the library makes a stream.
    var usesOriginalTracks = true
    /// Whether the video must play without `SubtitlePlaylist`, because of AirPlay or an earlier problem.
    var usesServerSubtitlePlaylists = false

    var convertsVideo: Bool { conversion == .everything }

    mutating func next(after problem: PlaybackProblem?, in situation: Situation) -> Step {
        // Converting the same thing again rarely helps, but a lost connection may take more than one try.
        let limit = problem != nil && situation.isConverted ? 1 : 2
        guard problem != .otherScreen, attempts < limit else { return .explain }
        attempts += 1
        if !situation.isMusic, problem != nil || attempts == limit {
            // The file itself may be the problem, or how the app corrects its subtitles.
            conversion = .everything
            usesServerSubtitlePlaylists = usesServerSubtitlePlaylists || situation.correctsSubtitles
        }
        searchesForServer = problem == nil
        return .openAgain(afterAWhile: attempts > 1)
    }

    /// Nothing arrives anymore, and nobody says why.
    /// - Returns: Whether opening the video again may help.
    mutating func nextWhenStuck(isMusic: Bool, isLibraryAnswering: Bool) -> Bool {
        guard attempts < 2 else { return false }
        attempts += 1
        if !isMusic, attempts == 2, isLibraryAnswering {
            conversion = .everything
        }
        searchesForServer = true
        return true
    }

    /// The picture is fine, but the player finds no sound in the file.
    /// - Returns: Whether new sound may help.
    mutating func nextWhenSilent() -> Bool {
        guard conversion == .asNeeded else { return false }
        conversion = .sound
        return true
    }

    mutating func brokeOff(at seconds: Double) {
        brokeOffSeconds = seconds
    }

    mutating func played(to seconds: Double) {
        if seconds > brokeOffSeconds + 10 {
            attempts = 0
        }
    }

    /// Whether to look for the library at its other addresses first. Once is enough.
    mutating func takeServerSearch() -> Bool {
        defer { searchesForServer = false }
        return searchesForServer
    }

    /// Someone chose something, so everything deserves another try.
    mutating func forgetAttempts() {
        attempts = 0
    }

    /// Starts with the original again.
    mutating func startOver() {
        attempts = 0
        conversion = .asNeeded
        usesOriginalTracks = true
    }

    mutating func beginAnotherItem() {
        brokeOffSeconds = 0
    }

    /// The player calls it the end when it can't get the rest of a video.
    func isRestMissing(at position: Double, of length: Double) -> Bool {
        // The stated length is often a little off.
        guard length - position > max(1, min(30, length * 0.05)) else { return false }
        // It ended at the same moment twice, so near the end this is probably really all there is.
        let isRepeated = attempts > 0 && abs(position - brokeOffSeconds) < 2
        return !(isRepeated && position > length * 0.9)
    }
}
