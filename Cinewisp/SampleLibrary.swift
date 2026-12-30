#if DEBUG
import AVFoundation
import CinewispCore
import Foundation
import SwiftUI

/// A small made-up library, with switches that let UI tests recreate problems.
@MainActor
final class SampleLibrary: SampleContent {
    private static let arguments = ProcessInfo.processInfo.arguments
    /// Long enough for a slow test machine to act while sign-in is still pending.
    private static let slowSignInSeconds = 12

    let playbackContext = PlaybackContext(
            chapters: [
                PlaybackChapter(id: 0, name: "Opening", startTicks: 0),
                PlaybackChapter(id: 1, name: "The journey begins", startTicks: 2_400_000_000),
                PlaybackChapter(id: 2, name: "The turning point", startTicks: 8_400_000_000)
            ],
            segments: [
                PlaybackSegment(
                    id: "demo-intro",
                    type: "Intro",
                    startTicks: 0,
                    endTicks: 600_000_000
                ),
                PlaybackSegment(
                    id: "demo-recap",
                    type: "Recap",
                    startTicks: 3_600_000_000,
                    endTicks: 4_200_000_000
                )
            ],
            trickplay: nil
        )
    let server = SampleLibrary.homeTheater
    let quickConnectRequest = QuickConnectRequest(code: "123456", secret: "ui-test-secret")
    var members = [LibraryMember(id: "demo-guest", name: "Alex", hasJoined: true)]
    let managesLibrary: Bool? = SampleLibrary.isTesting("unknown-permission") ? nil : !SampleLibrary.isTesting("guest")
    /// What was marked while the app is open.
    private var marks: [String: UserData] = [:]
    private var addedSubtitles: [PlaybackTrack] = []
    var resumeItems: [JellyfinItem] { [Self.resumeMovie].map(marked).filter(\.hasProgress) }
    var nextUpItems: [JellyfinItem] { [Self.episode].map(marked).filter { $0.userData?.played != true } }
    var featuredCollections: [JellyfinItem] { [marked(Self.collection)] }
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
    private var isSessionExpiryPending = SampleLibrary.isTesting("session-expired")
    private let discoveryGate = AsyncStream<Void>.makeStream()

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

    private static func isTesting(_ situation: String) -> Bool {
        isUITesting && arguments.contains("-ui-testing-\(situation)")
    }

    // MARK: Connecting

    var savedServerDefaults: UserDefaults {
        let suiteName = Self.isUITesting ? "easyfin.ui-tests.saved-servers" : "easyfin.demo.saved-servers"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Unable to create isolated sample preferences.")
        }
        if Self.isUITesting && !Self.isTesting("keep-saved-servers") {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    var initialSession: JellyfinSession? {
        Self.isTesting("signed-in") ? session(username: "Quick Connect User", at: server.address) : nil
    }

    var asksWhoIsWatching: Bool { Self.isTesting("choose-profile") }

    func reachableServers(from savedServers: [SavedServer]) -> [DiscoveredServer] {
        guard !Self.isTesting("server-unavailable") else { return [] }
        return savedServers.map {
            DiscoveredServer(id: $0.id, name: $0.name, address: $0.address, version: nil)
        }
    }

    func discoverServers() async throws -> [DiscoveredServer] {
        if Self.isTesting("slow-discovery") {
            var events = discoveryGate.stream.makeAsyncIterator()
            _ = await events.next()
            try Task.checkCancellation()
        }
        if Self.isTesting("endless-discovery") {
            try await Task.sleep(for: .seconds(600))
        }
        if Self.isTesting("discovery-failure") {
            throw JellyfinClientError.transport("Sample discovery failure")
        }
        return Self.isTesting("no-local-discovery") || Self.isTesting("server-unavailable") ? [] : [server]
    }

    func finishDiscoveryAfterManualEntry() {
        guard Self.isTesting("slow-discovery") else { return }
        discoveryGate.continuation.yield(())
        discoveryGate.continuation.finish()
    }

    func resolveServer() throws -> DiscoveredServer {
        if Self.isTesting("incomplete-setup") {
            throw JellyfinClientError.startupWizardIncomplete
        }
        return server
    }

    func signIn(username: String, isAddingProfile: Bool) async throws -> JellyfinSession {
        if isAddingProfile, Self.isTesting("slow-profile-authentication") {
            try await Task.sleep(for: .seconds(Self.slowSignInSeconds))
        }
        try Task.checkCancellation()
        if Self.isTesting("login-failure") {
            throw JellyfinClientError.unauthorized
        }
        return session(username: username, at: server.address)
    }

    func quickConnect(at address: URL, isAddingProfile: Bool) async throws -> JellyfinSession {
        let isSlow = isAddingProfile && Self.isTesting("slow-profile-authentication")
        try await Task.sleep(for: .seconds(isSlow ? Self.slowSignInSeconds : 1))
        try Task.checkCancellation()
        return session(username: "Quick Connect User", at: address)
    }

    func changePassword(from current: String) throws {
        if current == "wrong" { throw ProfileChangeError.wrongPassword }
    }

    func profiles(_ profiles: [SavedProfile], afterSigningInTo session: JellyfinSession) -> [SavedProfile] {
        let current = SavedProfile(serverName: server.name, session: session)
        let others = profiles.filter { $0.id != current.id }
        guard others.isEmpty else { return [current] + others }
        return [current, SavedProfile(
            serverName: server.name,
            session: JellyfinSession(
                serverURL: server.address,
                accessToken: "ui-test-kids-token",
                userID: "ui-test-kids-user",
                username: "Kids"
            )
        )]
    }

    private func session(username: String, at address: URL) -> JellyfinSession {
        JellyfinSession(
            serverURL: address,
            accessToken: "ui-test-token",
            userID: "ui-test-user",
            username: username
        )
    }

    // MARK: Browsing

    /// Smaller in tests of long lists, so a short one still needs several pages.
    var itemPageSize: Int { Self.isTesting("large-library") ? 12 : ItemPages.defaultPageSize }

    func libraries() throws -> [JellyfinItem] {
        if isSessionExpiryPending {
            isSessionExpiryPending = false
            throw JellyfinClientError.unauthorized
        }
        if libraryFailuresRemaining > 0 {
            libraryFailuresRemaining -= 1
            throw JellyfinClientError.transport("Sample library failure")
        }
        return Self.isTesting("no-libraries") ? [] : [Self.movieLibrary, Self.showLibrary, Self.musicLibrary]
    }

    func latestItems(in library: JellyfinItem) -> [JellyfinItem] {
        switch library.id {
        case Self.showLibrary.id: [Self.series, Self.followingEpisode].map(marked)
        case Self.musicLibrary.id: []
        default: [marked(Self.movie)]
        }
    }

    func item(id: String) -> JellyfinItem {
        marked([Self.resumeMovie, Self.episode].first { $0.id == id } ?? Self.movie)
    }

    /// Wide scenes only, so the symbols for missing pictures stay visible too. They're as wide as real ones,
    /// which shows whether a screen can hold them.
    func picture(for item: JellyfinItem, type: String) -> PlatformImage? {
        guard type == "Backdrop" else { return nil }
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
        return context.makeImage().map(PlatformImage.init(cgImage:))
    }

    func details(for item: JellyfinItem) -> JellyfinItem {
        marked(item.id == Self.movie.id ? Self.movie : item)
    }

    func update(_ userData: UserData, for item: JellyfinItem) {
        marks[item.id] = userData
    }

    private func marked(_ item: JellyfinItem) -> JellyfinItem {
        marks[item.id].map { item.copy(userData: $0) } ?? item
    }

    func titles(with person: JellyfinPerson, group: SearchGroup, startIndex: Int, limit: Int) -> ItemsResponse {
        // The sample director made only the movie.
        let items = person.type == "Actor" ? [Self.movie, Self.series] : [Self.movie]
        return page(of: items.filter { group.itemTypes.contains($0.type ?? "") }, startIndex: startIndex, limit: limit)
    }

    func similarItems(to item: JellyfinItem) -> [JellyfinItem] {
        libraryItems(parentID: nil).filter { $0.id != item.id }
    }

    func extras(for item: JellyfinItem) -> [JellyfinItem] {
        item.id == Self.movie.id ? Self.extras : []
    }

    func seasons(of series: JellyfinItem) -> [JellyfinItem] {
        series.id == Self.series.id ? [marked(Self.season)] : []
    }

    func episodeToPlay(in series: JellyfinItem) -> JellyfinItem? {
        series.id == Self.series.id ? marked(Self.episode) : nil
    }

    func itemPage(parentID: String?, filters: LibraryFilters, startIndex: Int, limit: Int) -> ItemsResponse {
        page(of: filteredItems(parentID: parentID, filters: filters), startIndex: startIndex, limit: limit)
    }

    func musicPage(_ category: MusicCategory, startIndex: Int, limit: Int) -> ItemsResponse {
        let items = switch category {
        case .artists:
            [Self.artist]
        case .albums(let artistID):
            artistID == nil || artistID == Self.artist.id ? [Self.album] : []
        case .songs(let albumID):
            albumID == nil || albumID == Self.album.id ? Self.tracks : []
        }
        return page(of: items, startIndex: startIndex, limit: limit)
    }

    func search(_ term: String, group: SearchGroup, startIndex: Int, limit: Int) -> ItemsResponse {
        let items = [
            Self.movie, Self.series, Self.episode, Self.followingEpisode,
            Self.collection, Self.artist, Self.album
        ] + Self.tracks
        let matches = items.filter {
            group.itemTypes.contains($0.type ?? "") && $0.name.localizedCaseInsensitiveContains(term)
        }
        return page(of: matches, startIndex: startIndex, limit: limit)
    }

    private func page(of items: [JellyfinItem], startIndex: Int, limit: Int) -> ItemsResponse {
        ItemsResponse(items: items.dropFirst(startIndex).prefix(limit).map(marked), totalRecordCount: items.count)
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
            if Self.isTesting("large-library") {
                return (1...30).map {
                    Self.movie.copy(id: "demo-large-\($0)", name: String(format: "Movie %02d", $0))
                }
            }
            return [Self.movie, Self.episode, Self.collection]
        }
    }

    private func filteredItems(parentID: String?, filters: LibraryFilters) -> [JellyfinItem] {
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

    func playlistItems(_ playlist: JellyfinItem) -> [JellyfinItem] {
        if let entries = playlistEntries[playlist.id] {
            return entries
        }
        let entries = [
            Self.movie.copy(playlistItemID: "demo-playlist-entry-movie"),
            Self.episode.copy(playlistItemID: "demo-playlist-entry-episode")
        ]
        playlistEntries[playlist.id] = entries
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

    func updatePlaylist(_ playlist: JellyfinItem) {
        playlists = playlists.map { $0.id == playlist.id ? playlist : $0 }
    }

    func deletePlaylist(_ playlist: JellyfinItem) {
        playlists.removeAll { $0.id == playlist.id }
        playlistEntries[playlist.id] = nil
    }

    func add(_ item: JellyfinItem, to playlist: JellyfinItem) {
        // Like a server, a show adds its episodes.
        let items = item.type == "Series" ? [Self.episode, Self.followingEpisode] : [item]
        playlistEntries[playlist.id] = playlistItems(playlist) + items.map {
            $0.copy(playlistItemID: "demo-playlist-entry-\(UUID().uuidString)")
        }
    }

    func remove(_ entry: JellyfinItem, from playlist: JellyfinItem) {
        playlistEntries[playlist.id]?.removeAll { $0.id == entry.id }
    }

    func move(_ entry: JellyfinItem, in playlist: JellyfinItem, to index: Int) {
        var entries = playlistItems(playlist)
        guard let currentIndex = entries.firstIndex(of: entry) else { return }
        entries.insert(entries.remove(at: currentIndex), at: min(max(index, 0), entries.count))
        playlistEntries[playlist.id] = entries
    }

    // MARK: Playback

    func nextEpisode(after item: JellyfinItem) -> JellyfinItem? {
        item.id == Self.episode.id ? Self.followingEpisode : nil
    }

    func playerItem(for item: JellyfinItem) -> AVPlayerItem? {
#if os(tvOS)
        guard item.type != "Audio", let ticks = item.runTimeTicks else { return nil }
        let recording = AVMutableComposition()
        recording.insertEmptyTimeRange(
            CMTimeRange(start: .zero, duration: CMTime(value: ticks, timescale: 10_000_000))
        )
        return AVPlayerItem(asset: recording)
#else
        return nil
#endif
    }

    func playbackPlan(
        for item: JellyfinItem,
        startTimeTicks: Int64,
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?
    ) -> PlaybackPlan {
        PlaybackPlan(
            itemID: item.id,
            url: URL(fileURLWithPath: "/"),
            mediaSourceID: "demo-source",
            playSessionID: "demo-session",
            playMethod: "DirectPlay",
            startTimeTicks: startTimeTicks,
            audioTracks: [
                PlaybackTrack(index: 1, name: "English", isDefault: true),
                PlaybackTrack(index: 2, name: "Director's commentary", isDefault: false)
            ],
            subtitleTracks: [
                PlaybackTrack(index: 3, name: "English", isDefault: true, isText: true),
                PlaybackTrack(index: 4, name: "Spanish", isDefault: false, isText: true)
            ] + addedSubtitles,
            selectedAudioIndex: audioStreamIndex ?? 1,
            selectedSubtitleIndex: subtitleStreamIndex ?? 3,
            needsSubtitleCorrection: true
        )
    }

    func subtitleMatches(in language: String) -> [SubtitleMatch] {
        [
            SubtitleMatch(id: "exact", name: "Sample movie, full version", isExactMatch: true),
            SubtitleMatch(id: "sounds", name: "Sample movie, with sounds", describesSounds: true)
        ]
    }

    func addSubtitles(_ match: SubtitleMatch) -> Int {
        let index = 5 + addedSubtitles.count
        addedSubtitles.append(PlaybackTrack(index: index, name: "Added subtitles", isDefault: false, isText: true))
        return index
    }

    // MARK: Items

    private static let homeTheater = DiscoveredServer(
        id: "demo-server",
        name: "Home Theater",
        address: {
            guard let url = URL(string: "http://jellyfin.test:8096") else {
                preconditionFailure("The UI test server URL must be valid.")
            }
            return url
        }(),
        version: "12.4.0"
    )

    private static let resumeMovie = JellyfinItem(
        id: "demo-movie",
        name: "The Great Adventure",
        type: "Movie",
        overview: "A sample movie for UI verification.",
        productionYear: 2025,
        seriesName: nil,
        parentIndexNumber: nil,
        indexNumber: nil,
        runTimeTicks: 10_800_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 3_600_000_000,
            played: false,
            playedPercentage: 33.3
        )
    )

    private static let movieLibrary = JellyfinItem(
        id: "demo-library",
        name: "Movies",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        collectionType: "movies"
    )

    private static let showLibrary = JellyfinItem(
        id: "demo-show-library",
        name: "Shows",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        collectionType: "tvshows"
    )

    private static let musicLibrary = JellyfinItem(
        id: "demo-music-library",
        name: "Music",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        collectionType: "music"
    )

    private static let artist = JellyfinItem(
        id: "demo-artist",
        name: "The Northlights",
        type: "MusicArtist",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let album = JellyfinItem(
        id: "demo-album",
        name: "Morning Roads",
        type: "MusicAlbum",
        overview: nil,
        productionYear: 2025,
        artists: ["The Northlights"],
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let tracks = [
        JellyfinItem(
            id: "demo-song-1", name: "First Light", type: "Audio", overview: nil,
            productionYear: 2025, indexNumber: 1, artists: ["The Northlights"],
            album: "Morning Roads", runTimeTicks: 1_800_000_000,
            imageTags: nil, backdropImageTags: nil, userData: nil
        ),
        JellyfinItem(
            id: "demo-song-2", name: "Open Sky", type: "Audio", overview: nil,
            productionYear: 2025, indexNumber: 2, artists: ["The Northlights"],
            album: "Morning Roads", runTimeTicks: 2_100_000_000,
            imageTags: nil, backdropImageTags: nil, userData: nil
        )
    ]

    private static let episode = JellyfinItem(
        id: "demo-episode",
        name: "A New Beginning",
        type: "Episode",
        overview: "The next episode is ready.",
        productionYear: 2025,
        seriesName: "The Great Story",
        parentIndexNumber: 2,
        indexNumber: 4,
        runTimeTicks: 27_000_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 0,
            played: false,
            playedPercentage: 0
        )
    )

    private static let followingEpisode = JellyfinItem(
        id: "demo-episode-2",
        name: "The Road Ahead",
        type: "Episode",
        overview: "The story continues.",
        productionYear: 2025,
        seriesName: "The Great Story",
        parentIndexNumber: 2,
        indexNumber: 5,
        runTimeTicks: 27_000_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let series = JellyfinItem(
        id: "demo-series",
        name: "The Great Story",
        type: "Series",
        overview: "A sample show for UI verification.",
        productionYear: 2025,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let season = JellyfinItem(
        id: "demo-season",
        name: "Season 2",
        type: "Season",
        overview: nil,
        productionYear: 2025,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let collection = JellyfinItem(
        id: "demo-collection",
        name: "Family Favorites",
        type: "BoxSet",
        overview: "A demo collection.",
        productionYear: 2025,
        genres: ["Family"],
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 0,
            played: false,
            playedPercentage: 0,
            isFavorite: true
        )
    )

    private static let playlist = JellyfinItem(
        id: "demo-playlist",
        name: "Family Night",
        type: "Playlist",
        overview: "A demo playlist of family favorites.",
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let extras = [
        ("trailer", "Trailer", "Trailer"), ("making", "Finding the Way Home", "BehindTheScenes"), ("scene", "The Old Lighthouse", "DeletedScene")
    ].map { id, name, kind in
        JellyfinItem(
            id: "demo-extra-\(id)", name: name, type: kind == "Trailer" ? "Trailer" : "Video", overview: nil, productionYear: nil,
            runTimeTicks: 1_800_000_000, imageTags: nil, backdropImageTags: nil, userData: nil, extraType: kind
        )
    }

    private static let movie = JellyfinItem(
        id: "demo-movie",
        name: "The Great Adventure",
        type: "Movie",
        overview: "A warm, sweeping adventure about finding the way home through an unfamiliar world.",
        productionYear: 2025,
        officialRating: "PG",
        communityRating: 8.7,
        genres: ["Adventure", "Family"],
        studios: [
            JellyfinStudio(id: "demo-studio", name: "\(ClientIdentity.applicationName) Studios")
        ],
        people: [
            JellyfinPerson(
                id: "demo-person-1",
                name: "Avery Stone",
                role: "Sam",
                type: "Actor",
                primaryImageTag: nil
            ),
            JellyfinPerson(
                id: "demo-person-2",
                name: "Morgan Lee",
                role: "Director",
                type: "Director",
                primaryImageTag: nil
            )
        ],
        runTimeTicks: 10_800_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 3_600_000_000,
            played: false,
            playedPercentage: 33.3,
            isFavorite: true
        ),
        copies: [
            VideoCopy(
                id: "demo-movie", name: "2160p", size: 9_600_000_000, runTimeTicks: 10_800_000_000, width: 3_840, height: 2_160
            ),
            VideoCopy(
                id: "demo-movie-small", name: "720p", size: 900_000_000, runTimeTicks: 10_800_000_000, width: 1_280, height: 720
            )
        ]
    )
}
#endif
