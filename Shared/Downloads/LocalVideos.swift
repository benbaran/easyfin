import CinewispCore
import Foundation

/// A downloaded video, ready to play without the server.
struct LocalVideo {
    let url: URL
    let mediaSourceID: String?
    let subtitles: [PlaybackTrack]
    let context: PlaybackContext
}

/// Videos on this device. The player uses them when it can, and the server for everything else.
@MainActor
protocol LocalVideos: AnyObject {
    func video(for item: JellyfinItem) -> LocalVideo?
    /// The files of a title that are here, in their order.
    func parts(of item: JellyfinItem) -> [JellyfinItem]
    func subtitles(for item: JellyfinItem, index: Int) async -> SubtitleCues?
    func nextEpisode(after item: JellyfinItem) -> JellyfinItem?
    /// Remembers where someone stopped, until the server knows it too.
    func stopped(itemID: String, at seconds: Double) -> OfflineProgress?
    func serverKnows(_ progress: OfflineProgress)
}
