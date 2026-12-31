@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct HomeModelTests: WholeAppTests {
    let store = CredentialStore(dataStore: MemoryCredentials())

    @Test
    func homeShowsWhatIsNewInEachLibrary() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            let path = request.url?.path ?? ""
            let query = request.url?.query() ?? ""
            if path.hasSuffix("Views") {
                return .init(json: """
                {"Items":[
                  {"Id":"movies","Name":"Movies","Type":"CollectionFolder","CollectionType":"movies"},
                  {"Id":"empty","Name":"Home Videos","Type":"CollectionFolder","CollectionType":"homevideos"},
                  {"Id":"sets","Name":"Collections","Type":"CollectionFolder","CollectionType":"boxsets"},
                  {"Id":"music","Name":"Music","Type":"CollectionFolder","CollectionType":"music"}
                ],"TotalRecordCount":4}
                """)
            }
            if path.hasSuffix("Latest") {
                if query.contains("parentId=movies") {
                    return .init(json: #"[{"Id":"film","Name":"Film","Type":"Movie"}]"#)
                }
                if query.contains("parentId=music") {
                    return .init(json: #"[{"Id":"album","Name":"Album","Type":"MusicAlbum"}]"#)
                }
                return .init(json: query.contains("parentId=sets") ? #"[{"Id":"set","Name":"Set"}]"# : "[]")
            }
            return .init(json: StubServer.items([]))
        })
        await appState.home.load()
        #expect(appState.home.recentlyAdded.map(\.title) == ["Recently Added in Movies", "Recently Added in Music"])
        #expect(appState.home.latestItems.map(\.id) == ["film"])
        #expect(appState.home.noticeMessage == nil)
    }

    @Test
    func aProblemWithLibrariesIsExplainedWithoutSigningOut() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 500) })
        await appState.home.load()
        #expect(appState.home.librariesErrorMessage != nil)
        #expect(!appState.home.hasLoadedLibraries)
        #expect(appState.account.session != nil)
    }

    @Test
    func leavingHomeWhileItLoadsStillFillsTheOtherScreens() async throws {
        try store.save(StubServer.session(user: "ana"))
        let library = homeServer()
        let answers = Gate()
        let server = StubServer { request in
            try library.reply(request).held(by: answers)
        }
        let appState = try makeAppState(server: server)
        let screen = Task { await appState.home.loadIfNeeded() }
        #expect(await eventually { !server.requestedPaths.isEmpty })
        screen.cancel()
        answers.open()
        #expect(await eventually { appState.home.hasLoadedLibraries && !appState.home.isLoading })
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(appState.home.librariesErrorMessage == nil)
    }

    @Test
    func comingBackShowsWhatWasWatchedElsewhere() async throws {
        try store.save(StubServer.session(user: "ana"))
        let hasWatchedMore = Flag()
        let appState = try makeAppState(server: StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("Views") {
                return .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
            }
            guard path == "/UserItems/Resume" else { return .init(json: StubServer.items([])) }
            return .init(json: """
            {"Items":[{"Id":"film","Name":"Film","Type":"Movie",
            "UserData":{"PlaybackPositionTicks":\(hasWatchedMore.isSet ? 900 : 100)}}],"TotalRecordCount":1}
            """)
        })
        await appState.home.load()
        #expect(appState.home.resumeItems.first?.userData?.playbackPositionTicks == 100)
        hasWatchedMore.set()
        await appState.connectionMayHaveChanged()
        #expect(appState.home.resumeItems.first?.userData?.playbackPositionTicks == 900)
        #expect(!appState.home.libraries.isEmpty)
    }

    @Test
    func refreshingProgressNeverCutsAFullLoadShort() async throws {
        try store.save(StubServer.session(user: "ana"))
        let library = homeServer()
        let answers = Gate()
        let appState = try makeAppState(server: StubServer { request in
            try library.reply(request).held(by: answers)
        })
        let load = Task { await appState.home.load() }
        #expect(await eventually { appState.home.isLoading })
        let progress = Task { await appState.home.loadProgress() }
        await Task.yield()
        answers.open()
        await progress.value
        await load.value
        #expect(appState.home.hasLoadedLibraries)
        #expect(!appState.home.isLoading)
    }

    @Test
    func removingFromContinueWatchingUpdatesHomeAndTellsTheServer() async throws {
        try store.save(StubServer.session(user: "ana"))
        let removed = Flag()
        let server = StubServer { request in
            let path = request.url?.path ?? ""
            if path == "/UserItems/film/UserData" {
                removed.set()
                return .init(json: #"{"PlaybackPositionTicks":0,"Played":false,"IsFavorite":true}"#)
            }
            if path.hasSuffix("Resume"), !removed.isSet {
                return .init(json: """
                {"Items":[{"Id":"film","Name":"Film","Type":"Movie","UserData":{"PlaybackPositionTicks":50}}],"TotalRecordCount":1}
                """)
            }
            return .init(json: StubServer.items([]))
        }
        let appState = try makeAppState(server: server)
        await appState.home.load()
        let film = try #require(appState.home.resumeItems.first)

        try await appState.actions.removeFromContinueWatching(film)
        #expect(appState.home.resumeItems.isEmpty)
        #expect(appState.actions.latestChange?.itemID == "film")
        #expect(appState.actions.latestChange?.userData.isFavorite == true)
    }

#if os(iOS)
    @Test
    func homeSharesWhatToContinueWithTheWidget() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            guard request.url?.path == "/UserItems/Resume" else { return .init(json: StubServer.items([])) }
            return .init(json: #"""
                {"Items":[{"Id":"film","Name":"Film","Type":"Movie","RunTimeTicks":36000000000,
                "UserData":{"PlaybackPositionTicks":9000000000,"PlayedPercentage":25,"Played":false}}],"TotalRecordCount":1}
                """#)
        })
        let suite = "AppStateTests.\(UUID().uuidString)"
        let shared = TopShelfStore(defaults: try #require(UserDefaults(suiteName: suite)), imageDirectory: nil)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let home = HomeModel(account: appState.account, playlists: appState.playlists, pictures: appState.pictures, topShelfStore: shared)
        await home.load()

        let title = try #require(shared.load()?.mostUseful.first)
        #expect(title.id == "film")
        #expect(title.subtitle == "45m left")
        #expect(title.progress == 0.25)

        // The next person's Home doesn't start with this one's videos, even before theirs have loaded.
        home.clear()
        #expect(shared.load() == nil)
    }
#endif

    @Test
    func aProblemWithAMenuActionIsExplainedAndChangesNothing() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 500) })
        appState.actions.perform { try await $0.setFavorite(true, for: self.item("film", type: "Movie")) }
        #expect(await eventually { appState.actions.errorMessage != nil })
        #expect(appState.actions.latestChange == nil)
        appState.account.signOut()
        #expect(appState.actions.errorMessage == nil)
    }
}
