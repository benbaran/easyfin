import AVFoundation
import CinewispCore
import Foundation

/// Stands in for a media library in Demo Mode and UI tests. Only debug builds contain an implementation.
@MainActor
protocol SampleContent: AnyObject {
    // Connecting
    var server: DiscoveredServer { get }
    var savedServerDefaults: UserDefaults { get }
    var initialSession: JellyfinSession? { get }
    /// Whether the app opens as if several people share the device.
    var asksWhoIsWatching: Bool { get }
    var quickConnectRequest: QuickConnectRequest { get }
    func reachableServers(from savedServers: [SavedServer]) -> [DiscoveredServer]
    func discoverServers() async throws -> [DiscoveredServer]
    func finishDiscoveryAfterManualEntry()
    func resolveServer() throws -> DiscoveredServer
    /// Everyone with an account, for inviting someone.
    var members: [LibraryMember] { get set }
    /// Whether the person who's signed in looks after the library, and can invite others.
    var managesLibrary: Bool? { get }
    func signIn(username: String, isAddingProfile: Bool) async throws -> JellyfinSession
    func quickConnect(at address: URL, isAddingProfile: Bool) async throws -> JellyfinSession
    func changePassword(from current: String) throws
    func profiles(_ profiles: [SavedProfile], afterSigningInTo session: JellyfinSession) -> [SavedProfile]

    // Browsing
    var itemPageSize: Int { get }
    var resumeItems: [JellyfinItem] { get }
    var nextUpItems: [JellyfinItem] { get }
    var featuredCollections: [JellyfinItem] { get }
    var filterOptions: LibraryFilterOptions { get }
    func libraries() throws -> [JellyfinItem]
    func latestItems(in library: JellyfinItem) -> [JellyfinItem]
    func item(id: String) -> JellyfinItem
    /// `nil` when the title has no picture of this kind.
    func picture(for item: JellyfinItem, type: String) -> PlatformImage?
    func details(for item: JellyfinItem) -> JellyfinItem
    func similarItems(to item: JellyfinItem) -> [JellyfinItem]
    func extras(for item: JellyfinItem) -> [JellyfinItem]
    func seasons(of series: JellyfinItem) -> [JellyfinItem]
    func episodeToPlay(in series: JellyfinItem) -> JellyfinItem?
    func itemPage(parentID: String?, filters: LibraryFilters, startIndex: Int, limit: Int) -> ItemsResponse
    func musicPage(_ category: MusicCategory, startIndex: Int, limit: Int) -> ItemsResponse
    func titles(with person: JellyfinPerson, group: SearchGroup, startIndex: Int, limit: Int) -> ItemsResponse
    /// Remembers something that was marked, until the app closes.
    func update(_ userData: UserData, for item: JellyfinItem)
    func search(_ term: String, group: SearchGroup, startIndex: Int, limit: Int) -> ItemsResponse

    // Playlists
    var playlists: [JellyfinItem] { get }
    func playlistItems(_ playlist: JellyfinItem) -> [JellyfinItem]
    func createPlaylist(named name: String) -> JellyfinItem
    func updatePlaylist(_ playlist: JellyfinItem)
    func deletePlaylist(_ playlist: JellyfinItem)
    func add(_ item: JellyfinItem, to playlist: JellyfinItem)
    func remove(_ entry: JellyfinItem, from playlist: JellyfinItem)
    func move(_ entry: JellyfinItem, in playlist: JellyfinItem, to index: Int)

    // Playback
    func subtitleMatches(in language: String) -> [SubtitleMatch]
    /// - Returns: The number of the new track.
    func addSubtitles(_ match: SubtitleMatch) -> Int
    var playbackContext: PlaybackContext { get }
    /// Whether playback should fail once, so recovery can be tested.
    var failsPlaybackAfterSeeking: Bool { get }
    /// A wait to explain, because sample videos never need one.
    var playbackWait: PlaybackWait? { get }
    /// The TV that seems to show the video, because simulators can't use AirPlay.
    var televisionName: String? { get }
    /// How many episodes start by themselves before asking whether anyone is still watching.
    var unattendedEpisodeLimit: Int { get }
    func nextEpisode(after item: JellyfinItem) -> JellyfinItem?
    /// Something for the system's own player to play, where the app uses it.
    func playerItem(for item: JellyfinItem) -> AVPlayerItem?
    func playbackPlan(
        for item: JellyfinItem,
        startTimeTicks: Int64,
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?
    ) -> PlaybackPlan
}
