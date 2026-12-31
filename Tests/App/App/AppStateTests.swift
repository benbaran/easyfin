@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct AppStateTests: WholeAppTests {
    let store = CredentialStore(dataStore: MemoryCredentials())

    @Test
    func siriAndSpotlightFindPlayAndShowTitles() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            let path = request.url?.path ?? ""
            let query = request.url?.query() ?? ""
            if path == "/Items" {
                return .init(json: query.contains("includeItemTypes=Movie")
                    ? StubServer.items(["film"]) : query.contains("includeItemTypes=Series")
                    ? StubServer.items(["show"], type: "Series") : StubServer.items([]))
            }
            if path == "/Items/show" {
                return .init(json: #"{"Id":"show","Name":"Show","Type":"Series"}"#)
            }
            if path == "/Items/film" {
                return .init(json: #"{"Id":"film","Name":"Film","Type":"Movie"}"#)
            }
            if path.hasSuffix("NextUp") {
                return .init(json: StubServer.items(["episode"], type: "Episode"))
            }
            if path.hasPrefix("/Items/") {
                return .init(status: 404)
            }
            return .init(json: StubServer.items([]))
        })
        #expect(try await appState.outsideRequests.titles(named: "sho").map(\.id) == ["film", "show"])

        await appState.outsideRequests.showTitle(id: "film")
        #expect(appState.outsideRequests.titleToShow?.id == "film")
        #expect(appState.nowPlaying.playback == nil)

        // A show starts with the episode that comes next.
        await appState.outsideRequests.playTitle(id: "show")
        #expect(await eventually { appState.nowPlaying.playback?.item.id == "episode" })
        appState.nowPlaying.closePlayer()

        await appState.outsideRequests.playTitle(id: "deleted")
        #expect(appState.account.errorMessage != nil)

        await appState.outsideRequests.continueWatching()
        #expect(appState.nowPlaying.playback?.item.id == "episode")
        appState.nowPlaying.closePlayer()
    }

    @Test
    func switchingProfilesReplacesWhatIsOnHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        let revision = appState.account.revision

        try await appState.switchProfile(ana)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.account.revision > revision)
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(try store.load()?.userID == "ana")
    }

    @Test
    func removingAProfileShowsTheNextOnesHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        let ben = try #require(appState.account.savedProfiles.first { $0.session.userID == "ben" })
        try appState.removeProfile(ben)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.home.libraries.isEmpty)
        #expect(await eventually { appState.home.hasLoadedLibraries && !appState.home.isLoading })
    }

    @Test
    func theNextProfileNeverSeesThePreviousProfilesHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        #expect(!appState.home.libraries.isEmpty)
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })

        try appState.account.switchProfile(ana)
        #expect(appState.home.libraries.isEmpty)
        #expect(!appState.home.hasLoadedLibraries)
    }

    @Test
    func musicContinuesAfterItsScreenClosesUntilSomethingElsePlays() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: homeServer())
        appState.nowPlaying.play(item("song", type: "Audio"))
        let music = try #require(appState.nowPlaying.playback)
#if os(macOS)
        // Music plays along the bottom of the Mac's window from the start.
        #expect(!appState.nowPlaying.isPlayerPresented)
#else
        #expect(appState.nowPlaying.isPlayerPresented)
        #expect(appState.nowPlaying.minimizedPlayback == nil)
#endif

        appState.nowPlaying.closePlayer()
        #expect(appState.nowPlaying.minimizedPlayback === music)
        appState.nowPlaying.showPlayer()
        #expect(appState.nowPlaying.playback === music)
        #expect(appState.nowPlaying.minimizedPlayback == nil)

        appState.nowPlaying.play(item("movie", type: "Movie"))
        #expect(appState.nowPlaying.playback !== music)
        appState.nowPlaying.closePlayer()
        #expect(appState.nowPlaying.playback == nil)
        #expect(!appState.nowPlaying.isPlayerPresented)
    }

    @Test
    func signingOutStopsMusic() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: homeServer())
        appState.nowPlaying.play(item("song", type: "Audio"))
        appState.nowPlaying.closePlayer()
        appState.account.signOut()
        #expect(appState.nowPlaying.playback == nil)
    }

    @Test
    func recentSearchesStayWithTheirProfileUntilItIsRemoved() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        let ben = try #require(appState.account.savedProfiles.first { $0.session.userID == "ben" })
        appState.account.rememberSearch("trains")

        try await appState.switchProfile(ana)
        #expect(appState.account.searches.isEmpty)
        appState.account.rememberSearch("comedy")
        #expect(appState.account.searches == ["comedy"])

        try await appState.switchProfile(ben)
        #expect(appState.account.searches == ["trains"])
        try appState.removeProfile(ben)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.account.searches == ["comedy"])
        appState.account.clearSearches()
        #expect(appState.account.searches.isEmpty)
    }

    @Test
    func closingAVideoShowsWhereItStopped() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            request.url?.path == "/Items/film"
                ? .init(json: #"{"Id":"film","Name":"Film","Type":"Movie","UserData":{"PlaybackPositionTicks":70}}"#)
                : .init(json: StubServer.items([]))
        })
        appState.nowPlaying.play(item("film", type: "Movie"))
        appState.nowPlaying.closePlayer()
        #expect(await eventually { appState.actions.latestChange?.userData.playbackPositionTicks == 70 })
    }
}
