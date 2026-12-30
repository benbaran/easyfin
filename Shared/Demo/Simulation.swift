import AVFoundation
import CinewispCore

/// What a made-up library can't do like a real one, because there's no video behind its titles and simulators have no
/// AirPlay. Everything else goes through the usual connection. Only Demo Mode and UI tests have one.
@MainActor
protocol Simulation: AnyObject {
    /// Something for the system's own player to play, where the app uses it.
    func playerItem(for item: JellyfinItem) -> AVPlayerItem?
    /// Whether playback should fail once, so recovery can be tested.
    var failsPlaybackAfterSeeking: Bool { get }
    /// A wait to explain, because sample videos never need one.
    var playbackWait: PlaybackWait? { get }
    /// The TV that seems to show the video.
    var televisionName: String? { get }
    /// How many episodes start by themselves before asking whether anyone is still watching.
    var unattendedEpisodeLimit: Int { get }
#if !os(tvOS)
    /// Moves downloads that have no real files.
    func transfers(for store: DownloadStore) -> any DownloadTransfers
#endif
}
