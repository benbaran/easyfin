#if DEBUG
import AVFoundation
import CinewispCore
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A small made-up library, with switches that let UI tests recreate problems. The app reaches it through `SampleServer`,
/// as if it were on the network.
@MainActor
final class SampleLibrary: Simulation {
    private static let arguments = ProcessInfo.processInfo.arguments
    /// Long enough for a slow test machine to act while sign-in is still pending.
    private static let slowSignInSeconds = 12
    private static let slowDiscoverySeconds = 20

    static let chapters = [
        PlaybackChapter(id: 0, name: "Opening", startTicks: 0),
        PlaybackChapter(id: 1, name: "The journey begins", startTicks: 2_400_000_000),
        PlaybackChapter(id: 2, name: "The turning point", startTicks: 8_400_000_000)
    ]
    static let segments = [
        PlaybackSegment(id: "demo-intro", type: "Intro", startTicks: 0, endTicks: 600_000_000),
        PlaybackSegment(id: "demo-recap", type: "Recap", startTicks: 3_600_000_000, endTicks: 4_200_000_000)
    ]
    static let userID = "ui-test-user"
    static let quickConnectName = "Quick Connect User"
    static let quickConnectCode = "123456"
    let server = SampleLibrary.homeTheater
    /// Everyone with an account, for inviting someone.
    var members = [LibraryMember(id: "demo-guest", name: "Alex", hasJoined: true)]
    /// Whether the person who's signed in looks after the library. Without an answer, the server has a problem.
    let managesLibrary: Bool? = SampleLibrary.isTesting("unknown-permission") ? nil : !SampleLibrary.isTesting("guest")
    /// What was marked while the app is open.
    private var marks: [String: UserData] = [:]
    private var addedSubtitles = 0
    var resumeItems: [JellyfinItem] { [Self.resumeMovie].map(marked).filter(\.hasProgress) }
    var nextUpItems: [JellyfinItem] { [Self.episode].map(marked).filter { $0.userData?.played != true } }
    /// Tests can ask right away instead of waiting for several countdowns.
    let unattendedEpisodeLimit = SampleLibrary.isTesting("still-watching") ? 0 : PlaybackController.unattendedEpisodeLimit
    let failsPlaybackAfterSeeking = SampleLibrary.isTesting("playback-failure")
    let playbackWait: PlaybackWait? = SampleLibrary.isTesting("slow-video") ? .converting : nil
    let televisionName = SampleLibrary.isTesting("on-tv") || SampleLibrary.arguments.contains("-demo-on-tv")
        ? "Living Room TV" : nil
    let filterOptions = LibraryFilterOptions(
        genres: ["Adventure", "Drama", "Family"],
        studios: ["\(ClientIdentity.applicationName) Studios"],
        years: [2025, 2024]
    )
    private(set) var playlists = [SampleLibrary.playlist]
    private var playlistEntries: [String: [JellyfinItem]] = [:]
    private var libraryFailuresRemaining = SampleLibrary.isTesting("libraries-failure") ? 1 : 0
    /// Whether the server gave up the sign-in. Signing in again always works.
    private(set) var isSessionExpired = SampleLibrary.isTesting("session-expired")
    private var hasSignedIn = SampleLibrary.isTesting("signed-in")
    private let credentials = CredentialStore(dataStore: SampleCredentials())
    private let savedAnswers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))
    private var earlierRequests: Set<String> = []

    static func requestedAtLaunch() -> SampleLibrary? {
        #if os(iOS)
        // Every tap waits until the screen stands still, which adds up to minutes on a slow test machine.
        // On Apple TV, the highlight would no longer find its way back after a menu.
        if isUITesting {
            UIView.setAnimationsEnabled(false)
        }
        #endif
        return isUITesting || arguments.contains("-demo-mode") ? SampleLibrary() : nil
    }

    private static let isUITesting = arguments.contains("-ui-testing")

    static func isTesting(_ situation: String) -> Bool {
        isUITesting && arguments.contains("-ui-testing-\(situation)")
    }

    // MARK: Connecting

    /// The app as it would be with a library like this at home.
    func makeAppState() -> AppState {
        SampleServer.library = self
        let defaults = makeDefaults()
        if Self.isTesting("signed-in") {
            saveOtherProfile()
            Diagnostics.attempt("Saving the sample sign-in", in: .storage) {
                try credentials.save(session(username: Self.quickConnectName), serverName: server.name)
            }
            SavedServerStore(defaults: defaults).remember(server)
        }
        let appState = AppState(
            credentialStore: credentials,
            defaults: defaults,
            locator: ServerLocator(urlSession: SampleServer.urlSession) { [weak self] in try await self?.discoverServers() ?? [] },
            purchaseStore: SamplePurchaseStore(),
            downloadFolder: .temporaryDirectory.appending(path: UUID().uuidString),
            savedAnswers: savedAnswers,
            simulation: self
        ) { [savedAnswers] in JellyfinClient(session: $0, urlSession: SampleServer.urlSession, savedAnswers: savedAnswers) }
        if !Self.isTesting("choose-profile") {
            appState.account.finishChoosingProfile()
        }
        return appState
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = Self.isUITesting ? "easyfin.ui-tests" : "easyfin.demo"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Unable to create isolated sample preferences.")
        }
        if Self.isUITesting && !Self.isTesting("keep-saved-choices") {
            defaults.removePersistentDomain(forName: suiteName)
        }
        defaults.set(members.map(\.id), forKey: "easyfin.invitedMembers")
        return defaults
    }

    var isReachable: Bool { !Self.isTesting("server-unavailable") }

    /// For a connection that's lost after the first look around: nothing in a library is answered a second time,
    /// and no search at all.
    func isGone(for request: Request) -> Bool {
        guard Self.isTesting("connection-lost"), request.path.first == "Items" else { return false }
        return request.query["searchTerm"] != nil || !earlierRequests.insert("\(request.path) \(request.query.sorted { $0.key < $1.key })").inserted
    }

    private func discoverServers() async throws -> [DiscoveredServer] {
        if Self.isTesting("slow-discovery") {
            try await Task.sleep(for: .seconds(Self.slowDiscoverySeconds))
        }
        if Self.isTesting("endless-discovery") {
            try await Task.sleep(for: .seconds(600))
        }
        return isReachable ? [server] : []
    }

    var isAddingProfile: Bool { hasSignedIn }

    func takeTimeIfAsked() async throws {
        guard Self.isTesting("slow-profile-authentication") else { return }
        try await Task.sleep(for: .seconds(Self.slowSignInSeconds))
    }

    func beginSession(for username: String) -> JellyfinSession {
        hasSignedIn = true
        isSessionExpired = false
        saveOtherProfile()
        return session(username: username)
    }

    /// Someone else already uses this device, so switching profiles can be shown.
    private func saveOtherProfile() {
        guard !Self.isTesting("session-expired") else { return }
        Diagnostics.attempt("Saving the other sample profile", in: .storage) {
            guard try credentials.loadProfiles().isEmpty else { return }
            let session = JellyfinSession(
                serverURL: server.address, accessToken: "ui-test-kids-token", userID: "ui-test-kids-user", username: "Kids"
            )
            try credentials.save(session.at(server), serverName: server.name)
        }
    }

    private func session(username: String) -> JellyfinSession {
        JellyfinSession(serverURL: server.address, accessToken: "ui-test-token", userID: Self.userID, username: username).at(server)
    }

#if !os(tvOS)
    func transfers(for store: DownloadStore) -> any DownloadTransfers { SampleTransfers(store: store) }
#endif

    // MARK: Browsing

    /// Smaller in tests of long lists, so a short one still needs several pages.
    private let largestPage = SampleLibrary.isTesting("large-library") ? 12 : Int.max

    func libraries() throws -> [JellyfinItem] {
        if libraryFailuresRemaining > 0 {
            libraryFailuresRemaining -= 1
            throw URLError(.cannotConnectToHost)
        }
        return Self.isTesting("no-libraries") ? [] : [Self.movieLibrary, Self.showLibrary, Self.musicLibrary]
    }

    func latestItems(inLibrary libraryID: String?) -> [JellyfinItem] {
        switch libraryID {
        case Self.showLibrary.id: [Self.series, Self.followingEpisode].map(marked)
        case Self.musicLibrary.id: []
        default: [marked(Self.movie)]
        }
    }

    func item(id: String) -> JellyfinItem? {
        let titles = playlists + Self.tracks + Self.extras + largeLibrary + [
            Self.movie, Self.episode, Self.followingEpisode, Self.followingEpisodePart, Self.series, Self.season, Self.collection,
            Self.artist, Self.album
        ]
        return titles.first { $0.id == id }.map(marked)
    }

    var artists: [JellyfinItem] { [Self.artist] }

    func albums(byArtist artistID: String?) -> [JellyfinItem] {
        artistID == nil || artistID == Self.artist.id ? [Self.album] : []
    }

    func songs(onAlbum albumID: String?) -> [JellyfinItem] {
        albumID == nil || albumID == Self.album.id ? Self.tracks : []
    }

    /// Wide scenes only, so the symbols for missing pictures stay visible too. They're as wide as real ones,
    /// which shows whether a screen can hold them.
    static let scene: Data? = {
        let size = CGSize(width: 1_600, height: 900)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        // Starts at the top, like the screen does.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let shades: [[CGFloat]] = [[0.35, 0.34, 0.84, 1], [1, 0.58, 0, 1]]
        let colors = shades.compactMap { CGColor(colorSpace: space, components: $0) }
        guard let sky = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0, 0.75]) else { return nil }
        context.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        context.setFillColor([1, 0.8, 0, 1])
        context.fillEllipse(in: CGRect(x: 1_080, y: 330, width: 200, height: 200))
        for (shade, height) in [(0.18, 420.0), (0.09, 280.0)] {
            context.setFillColor([shade, shade, shade, 1])
            context.move(to: CGPoint(x: 0, y: size.height))
            for step in 0...16 {
                let across = Double(step) * 100
                context.addLine(to: CGPoint(x: across, y: size.height - height - sin(across / 190 + height) * 90))
            }
            context.addLine(to: CGPoint(x: size.width, y: size.height))
            context.fillPath()
        }
        let data = NSMutableData()
        guard let picture = context.makeImage(),
              let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, picture, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }()

    /// Remembers something that was marked, until the app closes.
    func update(_ userData: UserData, for item: JellyfinItem) {
        marks[item.id] = userData
    }

    private func marked(_ item: JellyfinItem) -> JellyfinItem {
        marks[item.id].map { item.copy(userData: $0) } ?? item
    }

    func titles(withPerson personID: String, types: [String]) -> [JellyfinItem] {
        // The sample director made only the movie.
        let isActor = Self.movie.people?.first { $0.id == personID }?.type == "Actor"
        return (isActor ? [Self.movie, Self.series] : [Self.movie]).filter { types.contains($0.type ?? "") }
    }

    func titles(named term: String, types: [String]) -> [JellyfinItem] {
        let items = [
            Self.movie, Self.series, Self.episode, Self.followingEpisode,
            Self.collection, Self.artist, Self.album
        ] + Self.tracks
        return items.filter { types.contains($0.type ?? "") && $0.name.localizedCaseInsensitiveContains(term) }
    }

    func similarItems(to itemID: String) -> [JellyfinItem] {
        libraryItems(parentID: nil).filter { $0.id != itemID }
    }

    func extras(for itemID: String) -> [JellyfinItem] {
        itemID == Self.movie.id ? Self.extras : []
    }

    func seasons(ofSeries seriesID: String) -> [JellyfinItem] {
        seriesID == Self.series.id ? [marked(Self.season)] : []
    }

    func episodes(ofSeries seriesID: String) -> [JellyfinItem] {
        seriesID == Self.series.id ? [Self.episode, Self.followingEpisode].map(marked) : []
    }

    func episodeToPlay(inSeries seriesID: String) -> JellyfinItem? {
        seriesID == Self.series.id ? marked(Self.episode) : nil
    }

    func page(of items: [JellyfinItem], startIndex: Int, limit: Int) -> ItemsResponse {
        ItemsResponse(
            items: items.dropFirst(startIndex).prefix(min(limit, largestPage)).map(marked),
            totalRecordCount: items.count
        )
    }

    private var largeLibrary: [JellyfinItem] {
        guard Self.isTesting("large-library") else { return [] }
        return (1...30).map { Self.movie.copy(id: "demo-large-\($0)", name: String(format: "Movie %02d", $0)) }
    }

    private func libraryItems(parentID: String?) -> [JellyfinItem] {
        switch parentID {
        case Self.showLibrary.id:
            return [Self.series]
        case Self.series.id:
            return [Self.season]
        case Self.season.id:
            return [Self.episode]
        default:
            guard largeLibrary.isEmpty else { return largeLibrary }
            return [Self.movie, Self.episode, Self.collection]
        }
    }

    func filteredItems(parentID: String?, filters: LibraryFilters) -> [JellyfinItem] {
        var result = libraryItems(parentID: parentID).map(marked).filter { matches($0, filters: filters) }
        result.sort { lhs, rhs in
            switch filters.sort {
            case .name:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .year, .recent:
                return (lhs.productionYear ?? 0) > (rhs.productionYear ?? 0)
            case .rating:
                return (lhs.communityRating ?? 0) > (rhs.communityRating ?? 0)
            }
        }
        return result
    }

    private func matches(_ item: JellyfinItem, filters: LibraryFilters) -> Bool {
        (!filters.favoritesOnly || item.userData?.isFavorite == true)
            && matches(item, watch: filters.watch)
            && (!filters.collectionsOnly || item.type == "BoxSet")
            && (filters.genre.map { item.genres?.contains($0) == true } ?? true)
            && (filters.studio.map { selectedStudio in
                item.studios?.contains(where: { $0.name == selectedStudio }) == true
            } ?? true)
            && (filters.year.map { item.productionYear == $0 } ?? true)
    }

    private func matches(_ item: JellyfinItem, watch: WatchFilter) -> Bool {
        switch watch {
        case .any:
            return true
        case .watched:
            return item.userData?.played == true
        case .unwatched:
            return item.userData?.played != true
        }
    }

    // MARK: Playlists

    func playlistItems(_ playlistID: String) -> [JellyfinItem] {
        if let entries = playlistEntries[playlistID] {
            return entries
        }
        let entries = [
            Self.movie.copy(playlistItemID: "demo-playlist-entry-movie"),
            Self.episode.copy(playlistItemID: "demo-playlist-entry-episode")
        ]
        playlistEntries[playlistID] = entries
        return entries
    }

    func createPlaylist(named name: String) -> JellyfinItem {
        let playlist = JellyfinItem(
            id: "demo-playlist-\(UUID().uuidString)", name: name, type: "Playlist", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        playlists.append(playlist)
        playlistEntries[playlist.id] = []
        return playlist
    }

    func renamePlaylist(_ playlistID: String, to name: String) {
        playlists = playlists.map { $0.id == playlistID ? $0.copy(name: name) : $0 }
    }

    func deletePlaylist(_ playlistID: String) {
        playlists.removeAll { $0.id == playlistID }
        playlistEntries[playlistID] = nil
    }

    func add(_ itemIDs: [String], toPlaylist playlistID: String) {
        // Like a server, a show adds its episodes.
        let items = itemIDs.flatMap { id in id == Self.series.id ? episodes(ofSeries: id) : [item(id: id)].compactMap { $0 } }
        playlistEntries[playlistID] = playlistItems(playlistID) + items.map {
            $0.copy(playlistItemID: "demo-playlist-entry-\(UUID().uuidString)")
        }
    }

    func remove(_ entryIDs: [String], fromPlaylist playlistID: String) {
        playlistEntries[playlistID]?.removeAll { entryIDs.contains($0.playlistItemID ?? $0.id) }
    }

    func move(_ entryID: String, inPlaylist playlistID: String, to index: Int) {
        var entries = playlistItems(playlistID)
        guard let currentIndex = entries.firstIndex(where: { $0.playlistItemID == entryID }) else { return }
        entries.insert(entries.remove(at: currentIndex), at: min(max(index, 0), entries.count))
        playlistEntries[playlistID] = entries
    }

    // MARK: Playback

    func playerItem(for item: JellyfinItem) -> AVPlayerItem? {
#if os(tvOS)
        guard item.type != "Audio", let ticks = item.runTimeTicks else { return nil }
        let recording = AVMutableComposition()
        recording.insertEmptyTimeRange(
            CMTimeRange(start: .zero, duration: CMTime(value: ticks, timescale: Ticks.perSecond))
        )
        return AVPlayerItem(asset: recording)
#else
        return nil
#endif
    }

    /// The sound and subtitles of every sample video.
    var tracks: [[String: Any]] {
        func track(_ index: Int, _ type: String, _ title: String, isDefault: Bool = false) -> [String: Any] {
            var track: [String: Any] = [
                "Index": index, "Type": type, "Title": title, "IsDefault": isDefault, "IsTextSubtitleStream": type == "Subtitle"
            ]
            track["Language"] = ["English": "eng", "Spanish": "spa"][title]
            return track
        }
        return [
            track(1, "Audio", "English", isDefault: true),
            track(2, "Audio", "Director's commentary"),
            track(20, "Audio", "Spanish"),
            track(3, "Subtitle", "English", isDefault: true),
            track(4, "Subtitle", "Spanish")
        ] + (0..<addedSubtitles).map { track(5 + $0, "Subtitle", "Added subtitles") }
    }

    func addSubtitles() {
        addedSubtitles += 1
    }
}

/// Sign-ins that last until the app closes, so nothing reaches the Keychain.
private final class SampleCredentials: CredentialDataStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func load() throws -> Data? { lock.withLock { data } }
    func save(_ data: Data) throws { lock.withLock { self.data = data } }
    func delete() throws { lock.withLock { data = nil } }
}
#endif
