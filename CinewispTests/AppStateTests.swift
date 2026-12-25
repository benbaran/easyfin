@testable import Cinewisp
import Foundation
import Testing

@MainActor
struct AppStateTests {
    private let store = CredentialStore(dataStore: MemoryCredentials())

    @Test
    func restoresTheLastProfileAndLoadsHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        #expect(appState.session?.userID == "ben")
        #expect(appState.savedProfiles.count == 2)

        await appState.loadHome()
        #expect(appState.libraries.map(\.name) == ["Movies"])
        #expect(appState.hasLoadedLibraries)
        #expect(appState.librariesErrorMessage == nil)
    }

    @Test
    func aProblemWithLibrariesIsExplainedWithoutSigningOut() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 500) })
        await appState.loadHome()
        #expect(appState.librariesErrorMessage != nil)
        #expect(!appState.hasLoadedLibraries)
        #expect(appState.session != nil)
    }

    @Test
    func aRejectedSignInReturnsToSignInAndForgetsOnlyThatProfile() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 401) })
        await appState.loadHome()
        #expect(appState.session == nil)
        #expect(appState.savedProfiles.map(\.session.userID) == ["ana"])
        #expect(appState.errorMessage == AppState.sessionExpiredMessage)
    }

    @Test
    func switchingProfilesReplacesWhatIsOnHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.loadHome()
        let ana = try #require(appState.savedProfiles.first { $0.session.userID == "ana" })
        let revision = appState.profileRevision

        try await appState.switchProfile(ana)
        #expect(appState.session?.userID == "ana")
        #expect(appState.profileRevision > revision)
        #expect(appState.libraries.map(\.name) == ["Movies"])
        #expect(try store.load()?.userID == "ana")
    }

    @Test
    func signingOutForgetsEveryProfileAndEndsEachSessionOnTheServer() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let server = homeServer()
        let appState = try makeAppState(server: server)
        appState.signOut()
        #expect(appState.session == nil)
        #expect(appState.savedProfiles.isEmpty)
        #expect(try store.loadProfiles().isEmpty)
        #expect(await eventually { server.requestedPaths.filter { $0 == "/Sessions/Logout" }.count == 2 })
    }

    @Test
    func signingOutWorksWhenTheServerIsUnreachable() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 503) })
        appState.signOut()
        #expect(appState.session == nil)
        #expect(try store.load() == nil)
        #expect(appState.errorMessage == nil)
    }

    @Test
    func musicContinuesAfterItsScreenClosesUntilSomethingElsePlays() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: homeServer())
        appState.play(item("song", type: "Audio"))
        let music = try #require(appState.playback)
        #expect(appState.isPlayerPresented)
        #expect(appState.minimizedMusic == nil)

        appState.closePlayer()
        #expect(appState.minimizedMusic === music)
        appState.showPlayer()
        #expect(appState.playback === music)
        #expect(appState.minimizedMusic == nil)

        appState.play(item("movie", type: "Movie"))
        #expect(appState.playback !== music)
        appState.closePlayer()
        #expect(appState.playback == nil)
        #expect(!appState.isPlayerPresented)
    }

    @Test
    func signingOutStopsMusic() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: homeServer())
        appState.play(item("song", type: "Audio"))
        appState.closePlayer()
        appState.signOut()
        #expect(appState.playback == nil)
    }

    private func item(_ id: String, type: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }

    private func homeServer() -> StubServer {
        StubServer { request in
            request.url?.path.hasSuffix("Views") == true
                ? .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
                : .init(json: StubServer.items([]))
        }
    }

    private func makeAppState(server: StubServer) throws -> AppState {
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        return AppState(credentialStore: store, defaults: defaults) { server.client(for: $0) }
    }
}
