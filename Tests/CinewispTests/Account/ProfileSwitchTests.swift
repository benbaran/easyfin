@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Someone else opens their profile while the library still works on what the previous person asked for.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct ProfileSwitchTests {
    private let store = CredentialStore(dataStore: MemoryCredentials())
    private let gate = Gate()

    @Test
    func aNewPlaylistStaysWithWhoeverMadeIt() async throws {
        let appState = try anasApp { path in path == "/Playlists" ? #"{"Id":"new"}"# : #"{"Id":"new","Name":"Ana's","Type":"Playlist"}"# }
        let creating = Task { try await appState.playlists.create(named: "Ana's") }
        try await bensTurn(in: appState)
        await #expect(throws: CancellationError.self) { try await creating.value }
        #expect(appState.playlists.all.isEmpty)
    }

    @Test
    func watchedMarksStayWithWhoeverMadeThem() async throws {
        let appState = try anasApp { _ in #"{"Played":true,"PlaybackPositionTicks":0}"# }
        let marking = appState.actions.perform { try await $0.setPlayed(true, for: Self.film) }
        try await bensTurn(in: appState)
        await marking.value
        // Nothing went wrong, so nothing is explained.
        #expect(appState.actions.latestChange == nil)
        #expect(appState.actions.errorMessage == nil)
    }

    @Test
    func aShowNeverStartsForTheNextPerson() async throws {
        let appState = try anasApp { path in
            path.hasSuffix("Seasons") || path.hasSuffix("NextUp")
                ? #"{"Items":[{"Id":"one","Name":"One","Type":"Episode"}],"TotalRecordCount":1}"# : StubServer.items([])
        }
        let starting = try #require(appState.nowPlaying.playFromCard(Self.show))
        try await bensTurn(in: appState)
        await starting.value
        #expect(appState.nowPlaying.playback == nil)
        #expect(!appState.nowPlaying.isOfferPresented)
    }

    @Test
    func aTitleOpenedFromSiriIsForgottenWithoutAMessage() async throws {
        let appState = try anasApp { _ in #"{"Id":"film","Name":"Film","Type":"Movie"}"# }
        let showing = Task { await appState.outsideRequests.showTitle(id: "film") }
        try await bensTurn(in: appState)
        await showing.value
        #expect(appState.outsideRequests.titleToShow == nil)
        #expect(appState.account.errorMessage == nil)
    }

    @Test
    func rowsOnHomeAreDroppedWithTheirPerson() async throws {
        // Ben's own rows can't load, so they don't cover up what Ana's late answer would leave behind.
        let gate = gate
        let appState = try app(server: StubServer { request in
            Self.isAnas(request) ? .init(json: StubServer.items(["anas-film"]), gate: gate) : .init(status: 500)
        })
        let loading = Task { await appState.home.load() }
        try await bensTurn(in: appState)
        await loading.value
        #expect(await eventually { !appState.home.isLoading })
        #expect(appState.home.resumeItems.isEmpty)
    }

    @Test
    func aRejectedSignInNeverEndsTheNextPersons() async throws {
        let gate = gate
        let appState = try app(server: StubServer { request in
            guard Self.isAnas(request) else { return .init(json: StubServer.items([])) }
            // The second question confirms that the sign-in really ended.
            return .init(status: 401, gate: request.url?.path == "/Users/Me" ? gate : nil)
        })
        _ = appState.presentableMessage(for: JellyfinClientError.unauthorized)
        let check = try #require(appState.account.signInCheck)
        try await bensTurn(in: appState)
        await check.value
        #expect(appState.account.session?.userID == "ben")
        #expect(appState.account.savedProfiles.count == 2)
        #expect(appState.account.errorMessage == nil)
    }

    @Test
    func signingOutRemovesDownloadsFromTheDevice() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let downloads = DownloadStore(root: folder)
        downloads.save([DownloadRecord(item: Self.film, userID: "ana"), DownloadRecord(item: Self.film, userID: "ben")])
        let appState = try app(server: StubServer { _ in .init(json: "{}") }, downloadFolder: folder)
        #expect(appState.downloads.visible.count == 1)

        // Removing one person's profile keeps what everyone else has.
        let ben = try #require(appState.account.savedProfiles.first { $0.session.userID == "ben" })
        try appState.removeProfile(ben)
        #expect(try downloads.load().map(\.userID) == ["ana"])
        appState.signOut()
        #expect(try downloads.load().isEmpty)
    }

    @Test
    func theAppKeepsEveryChoiceInTheStorageItWasGiven() throws {
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        let appState = AppState(credentialStore: store, defaults: defaults)
        appState.watching.autoplaysNextEpisode = false
        appState.choices.copies.choose("copy", for: "film", userID: "ana")
        try store.save(StubServer.session(user: "ana"))
        let reopened = AppState(credentialStore: store, defaults: defaults) { StubServer { _ in .init(json: "{}") }.client(for: $0) }
        #expect(!reopened.watching.autoplaysNextEpisode)
        #expect(reopened.choices.copies.copyID(for: "film", userID: "ana") == "copy")
    }

    // MARK: Helpers

    nonisolated private static func isAnas(_ request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: "Authorization")?.contains("token-ana") == true
    }

    /// Ana is watching. Her answers wait until it's Ben's turn, and his library is empty.
    private func anasApp(answering json: @escaping @Sendable (String) -> String) throws -> AppState {
        let gate = gate
        return try app(server: StubServer { request in
            guard Self.isAnas(request) else { return .init(json: StubServer.items([])) }
            return .init(json: json(request.url?.path ?? ""), gate: gate)
        })
    }

    private func app(server: StubServer, downloadFolder: URL? = nil) throws -> AppState {
        try store.save(StubServer.session(user: "ben"))
        try store.save(StubServer.session(user: "ana"))
        return AppState(
            credentialStore: store,
            defaults: try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)")),
            locator: ServerLocator(urlSession: server.urlSession, nearby: { [] }),
            downloadFolder: downloadFolder
        ) { server.client(for: $0) }
    }

    private func bensTurn(in appState: AppState) async throws {
        #expect(await eventually { gate.isReached })
        let ben = try #require(appState.account.savedProfiles.first { $0.session.userID == "ben" })
        try appState.account.switchProfile(ben)
        gate.open()
    }

    private static let film = title("film", type: "Movie")
    private static let show = title("show", type: "Series")

    private static func title(_ id: String, type: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }
}
