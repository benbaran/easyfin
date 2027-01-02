@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Demo Mode and UI tests are only worth something if the pretend server answers like a real one.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct SampleServerTests {
    private let library = SampleLibrary()
    private let appState: AppState

    init() async throws {
        appState = library.makeAppState()
        try await signIn()
        // Signing in opens Home by itself.
        let home = appState.home
        #expect(await eventually { !home.isLoading && !home.recommendedItems.isEmpty })
    }

    /// All suites start at once. On a slow machine, the first answer can take longer than the app waits for a library.
    private func signIn() async throws {
        for _ in 0..<5 {
            do {
                return try await appState.account.signIn(server: "jellyfin.test", username: "Sam", password: "secret")
            } catch JellyfinClientError.transport {
                continue
            }
        }
        try await appState.account.signIn(server: "jellyfin.test", username: "Sam", password: "secret")
    }

    @Test
    func aSongHasWordsAndOthersThatFit() async throws {
        let song = SampleLibrary.tracks[0]
        await appState.nowPlaying.playSimilarSongs(to: SampleLibrary.album).value
        let playback = try #require(appState.nowPlaying.playback)
        #expect(playback.playlist.map(\.id) == SampleLibrary.tracks.map(\.id))
        await playback.prepare()
        #expect(await eventually { playback.lyrics != nil })
        #expect(playback.currentLyric?.text == SampleLibrary.lyrics.first)
        playback.seek(to: 5)
        #expect(playback.currentLyric?.text == SampleLibrary.lyrics[1])

        // The next song has none, so the words of this one must not stay.
        await playback.playNext()
        #expect(playback.item.id != song.id)
        #expect(playback.lyrics == nil)
        appState.nowPlaying.stopPlayback()
    }

    @Test
    func theSecondEpisodeIsInTwoFiles() async throws {
        let client = try #require(appState.client)
        let episode = try await client.item(id: "demo-episode-2")
        #expect(try await client.parts(of: episode).map(\.name) == ["The Road Ahead · Part 1", "The Road Ahead · Part 2"])
        #expect(try await client.length(of: episode) == 27_000_000_000)
    }

    @Test
    func homeHasEveryRow() {
        #expect(appState.home.libraries.map(\.name) == ["Movies", "Shows", "Music"])
        #expect(appState.home.resumeItems.map(\.id) == ["demo-movie"])
        #expect(appState.home.nextUpItems.map(\.id) == ["demo-episode"])
        #expect(appState.home.featuredCollections.map(\.id) == ["demo-collection"])
        #expect(appState.home.recentlyAdded.count == 2)
        #expect(appState.home.noticeMessage == nil)
        #expect(appState.home.librariesErrorMessage == nil)
        #expect(appState.playlists.all.map(\.name) == ["Family Night"])
    }

    @Test
    func someoneElseAlreadyUsesTheDevice() throws {
        #expect(appState.account.savedProfiles.map(\.session.username) == ["Sam", "Kids"])
        let kids = try #require(appState.account.savedProfiles.last)
        #expect(try appState.account.switchProfile(kids))
        #expect(appState.account.session?.username == "Kids")
    }

    /// What's saved for a profile depends on the address, so it can't turn into another one.
    @Test
    func aLibraryKeepsTheAddressWhereItWasFound() async throws {
        let found = try await appState.servers.resolve(library.server.address.absoluteString)
        #expect(found.address == library.server.address)
        #expect(found.id == library.server.id)
    }

    @Test
    func aMoviePageIsComplete() async throws {
        let movie = try #require(appState.home.resumeItems.first)
        let page = TitlePageModel(item: movie)
        await page.load(appState: appState)
        #expect(page.item.people?.count == 2)
        #expect(VideoCopy.choices(for: page.item).count == 2)
        #expect(page.extras.map(\.name) == ["Trailer", "Finding the Way Home", "The Old Lighthouse"])
        #expect(page.isFavorite)

        await page.toggleFavorite(appState: appState)
        await page.togglePlayed(appState: appState)
        let change = try #require(appState.actions.latestChange)
        #expect(change.userData.played == true)
        #expect(change.userData.isFavorite == false)
        #expect(try await appState.outsideRequests.item(id: movie.id)?.userData == change.userData)
    }

    @Test
    func aShowStartsWithItsNextEpisode() async throws {
        let show = try #require(try await appState.outsideRequests.titles(named: "Great Story").first)
        let page = TitlePageModel(item: show)
        await page.load(appState: appState)
        #expect(page.playableItem?.id == "demo-episode")
        let client = try #require(appState.client)
        let episode = try #require(page.playableItem)
        #expect(try await client.nextEpisode(after: episode)?.id == "demo-episode-2")
    }

    @Test
    func aVideoHasItsTracksAndGetsMore() async throws {
        let client = try #require(appState.client)
        let movie = try #require(try await appState.outsideRequests.item(id: "demo-movie"))
        let plan = try await client.playbackPlan(for: movie, expectedLanguages: ExpectedLanguages(device: ["de-DE"]))
        #expect(plan.audioTracks.map(\.name) == ["English", "Director's commentary", "Spanish"])
        #expect(plan.subtitleTracks.map(\.name) == ["English", "Spanish"])
        #expect(plan.selectedAudioIndex == 1)
        #expect(plan.selectedSubtitleIndex == 3)
        #expect(plan.needsSubtitleCorrection)
        #expect(!plan.isConverted)
        #expect(try await client.playbackContext(for: movie.id).segments.map(\.type) == ["Intro", "Recap"])
        #expect(try await client.playbackContext(for: movie.id).chapters.count == 3)

        let before = try await client.tracks(of: movie.id)
        let match = try #require(try await client.subtitleMatches(for: movie.id, language: "eng").first)
        #expect(match.isExactMatch)
        try await client.addSubtitles(match, to: movie.id)
        #expect(try await client.tracks(of: movie.id).subtitlesAdded(since: before)?.name == "Added subtitles")
    }

    @Test
    func listsAreFilteredAndSearched() async throws {
        let client = try #require(appState.client)
        #expect(try await client.itemPage(parentID: "demo-library").items.count == 3)
        #expect(try await client.itemPage(filters: LibraryFilters(favoritesOnly: true)).items.count == 2)
        #expect(try await client.itemPage(personID: "demo-person-2", itemTypes: ["Movie"]).items.map(\.id) == ["demo-movie"])
        #expect(try await client.musicSongPage(albumID: "demo-album").items.count == 2)
        #expect(try await client.filterOptions(parentID: nil).years == [2025, 2024])
        let picture = try await client.artworkData(for: JellyfinItem.sampleMovie, type: "Backdrop")
        #expect(PlatformImage(data: picture) != nil)
    }

    @Test
    func playlistsRememberChanges() async throws {
        let playlists = appState.playlists
        try await playlists.create(named: "Weekend")
        let weekend = try #require(playlists.all.last)
        #expect(weekend.name == "Weekend")
        let show = try #require(try await appState.outsideRequests.item(id: "demo-series"))
        try await playlists.add(show, to: weekend)
        var entries = try await playlists.items(in: weekend)
        #expect(entries.map(\.id) == ["demo-episode", "demo-episode-2"])
        try await playlists.move(entries[1], in: weekend, to: 0)
        entries = try await playlists.items(in: weekend)
        #expect(entries.map(\.id) == ["demo-episode-2", "demo-episode"])
        try await playlists.remove(entries[0], from: weekend)
        #expect(try await playlists.items(in: weekend).map(\.id) == ["demo-episode"])
        try await playlists.delete(weekend)
        #expect(playlists.all.map(\.name) == ["Family Night"])
    }

#if os(iOS)
    @Test
    func peopleAreInvited() async throws {
        let invitations = appState.invitations
        #expect(await invitations.isAllowed() == true)
        try await invitations.load()
        #expect(invitations.joined.map(\.name) == ["Alex"])
        _ = try await invitations.invite("Robin")
        let robin = try #require(invitations.waiting.first)
        _ = try await invitations.inviteAgain(robin)
        try await invitations.cancel(robin)
        #expect(invitations.waiting.isEmpty)
    }
#endif

    @Test
    func passwordsAreChecked() async throws {
        let profile = try #require(appState.account.savedProfiles.first)
        await #expect(throws: ProfileChangeError.wrongPassword) {
            try await appState.account.changePassword(of: profile, from: "wrong", to: "long enough")
        }
        try await appState.account.changePassword(of: profile, from: "secret", to: "long enough")
        await #expect(throws: DeviceApprovalError.unknownCode) { try await appState.account.approveDevice(code: "000000") }
        try await appState.account.approveDevice(code: "123456")
    }
}

private extension JellyfinItem {
    static let sampleMovie = JellyfinItem(
        id: "demo-movie", name: "", type: "Movie", overview: nil, productionYear: nil,
        runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
    )
}
