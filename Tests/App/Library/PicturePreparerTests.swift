@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PicturePreparerTests {
    private let folder: URL
    private let cache: ArtworkCache
    private let savedAnswers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))
    nonisolated private static let picture = TestPicture.png(width: 1, height: 1)

    init() {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        cache = ArtworkCache(directory: folder)
    }

    @Test
    func picturesAreThereBeforeTheirCardAppears() async throws {
        let server = StubServer { _ in .init(data: Self.picture) }
        let (account, preparer) = try makePreparer(server: server)
        preparer.prepare([Self.item("film")], as: .poster)
        #expect(await eventually { hasSavedPicture })

        // The card asks for exactly the picture that was saved.
        let shape = MediaCard.Shape.poster
        _ = try await account.client?.artworkData(
            for: Self.item("film"), type: shape.pictureType, maxWidth: shape.pictureWidth
        )
        preparer.prepare([Self.item("film")], as: .poster)
        #expect(await isIdle(server))
        #expect(server.requestedPaths == ["/Items/film/Images/Primary"])
        await cache.removeAll()
    }

    @Test
    func waitsWhileSomethingMoreImportantIsGoingOn() async throws {
        let server = StubServer { _ in .init(data: Self.picture) }
        let (_, preparer) = try makePreparer(server: server)
        var isWatching = true
        preparer.canWork = { !isWatching }
        preparer.prepare([Self.item("older")], as: .poster)
        preparer.prepare([Self.item("newer")], as: .poster)
        #expect(await isIdle(server))
        #expect(server.requestedPaths.isEmpty)

        isWatching = false
        #expect(await eventually { server.requestedPaths.count == 2 })
        // What someone opened last comes first.
        #expect(server.requestedPaths.first == "/Items/newer/Images/Primary")
        await cache.removeAll()
    }

    @Test
    func stopsAskingAServerThatIsGone() async throws {
        let server = StubServer { _ in .init(failure: URLError(.cannotConnectToHost)) }
        let (_, preparer) = try makePreparer(server: server)
        preparer.prepare((0..<20).map { Self.item("film-\($0)") }, as: .poster)
        #expect(await eventually { server.requestedPaths.count == 3 })
        #expect(await isIdle(server))
        #expect(server.requestedPaths.count == 3)
    }

    @Test
    func openingALibrarySoonFindsItsPostersReady() async throws {
        let server = StubServer { request in
            guard request.url?.path == "/Items" else { return .init(data: Self.picture) }
            return .init(json: #"{"Items":[{"Id":"film","Name":"Film","Type":"Movie","ImageTags":{"Primary":"tag"}}],"TotalRecordCount":1}"#)
        }
        let (_, preparer) = try makePreparer(server: server)
        for _ in 0..<2 {
            preparer.prepareLibraries([Self.item("movies", library: "movies")])
            // The last question is for the casts.
            #expect(await eventually { server.requestedPaths.count == 3 })
            #expect(await isIdle(server))
        }
        #expect(server.requestedPaths == ["/Items", "/Items/film/Images/Primary", "/Items"])
        await cache.removeAll()
    }

    @Test
    func theRestOfALibraryIsSavedForLater() async throws {
        let server = StubServer { request in
            let items = URLComponents(url: request.url ?? .temporaryDirectory, resolvingAgainstBaseURL: false)?.queryItems
            let start = items?.first { $0.name == "startIndex" }?.value.flatMap(Int.init) ?? 0
            return .init(json: StubServer.items((start..<min(start + 100, 230)).map(String.init), total: 230))
        }
        let (account, preparer) = try makePreparer(server: server)
        preparer.prepareLibraries([Self.item("movies", library: "movies")])
        // Three pages of titles, and three with their casts.
        #expect(await eventually { server.requestedPaths.count == 6 })
        #expect(await isIdle(server))
        // The library's own screen finds all of it.
        for start in [0, 100, 200] {
            var page: ItemsResponse?
            // Asking comes first, and a busy device takes a moment to save the answer.
            for _ in 0..<100 where page == nil {
                page = await account.recall { try await $0.itemPage(parentID: "movies", startIndex: start) }
                if page == nil { try await Task.sleep(for: .milliseconds(100)) }
            }
            #expect(page?.items.first?.id == String(start))
        }

        // The next time, only the beginning is worth another question.
        preparer.clear()
        preparer.prepareLibraries([Self.item("movies", library: "movies")])
        #expect(await eventually { server.requestedPaths.count == 7 })
        #expect(await isIdle(server))
        #expect(server.requestedPaths.count == 7)
        await savedAnswers.removeAll()
    }

    /// Nobody opened this show while the library was there.
    @Test
    func aShowHasItsEpisodesWithoutAConnection() async throws {
        let server = StubServer { request in
            request.url?.query()?.contains("Episode") == true ? .init(json: """
            {"Items":[{"Id":"season","Name":"Season 1","Type":"Season","SeriesId":"show","IndexNumber":1},
            {"Id":"pilot","Name":"Pilot","Type":"Episode","SeriesId":"show","ParentIndexNumber":1,"IndexNumber":1}],"TotalRecordCount":2}
            """) : .init(json: #"{"Items":[{"Id":"show","Name":"Show","Type":"Series","People":[{"Id":"kim","Name":"Kim"}]}],"TotalRecordCount":1}"#)
        }
        let (_, preparer) = try makePreparer(server: server)
        preparer.prepareLibraries([Self.item("shows", library: "tvshows")])
        // The list, the casts, and the episodes.
        #expect(await eventually { server.requestedPaths.count == 3 })
        #expect(await isIdle(server))

        server.reply = { _ in .init(failure: URLError(.cannotConnectToHost)) }
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        let appState = AppState.forTest(store: store, server: server, savedAnswers: savedAnswers)
        let page = TitlePageModel(item: JellyfinItem(
            id: "show", name: "Show", type: "Series", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        ))
        // A slow device takes a moment to save what just arrived.
        for _ in 0..<1_000 where page.episodes.isEmpty {
            await page.load(appState: appState)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(page.item.people?.map(\.name) == ["Kim"])
        #expect(page.episodes.map(\.id) == ["pilot"])
        #expect(page.playableItem?.id == "pilot")
        #expect(page.errorMessage != nil)
        await savedAnswers.removeAll()
    }

    @Test
    func signingOutForgetsWhatWasWaiting() async throws {
        let server = StubServer { _ in .init(data: Self.picture) }
        let (_, preparer) = try makePreparer(server: server)
        var isWatching = true
        preparer.canWork = { !isWatching }
        preparer.prepare([Self.item("film")], as: .poster)
        preparer.clear()
        isWatching = false
        #expect(await isIdle(server))
        #expect(server.requestedPaths.isEmpty)
    }

    /// Asking for a picture comes first, and a slow device takes a moment to save it.
    private var hasSavedPicture: Bool {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return files.contains { !$0.hasDirectoryPath }
    }

    /// Whether nothing more is asked for.
    private func isIdle(_ server: StubServer) async -> Bool {
        let count = server.requestedPaths.count
        return await stays(for: .milliseconds(300)) { server.requestedPaths.count == count }
    }

    private func makePreparer(server: StubServer) throws -> (AccountModel, PicturePreparer) {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        let defaults = MemoryDefaults()
        let locator = ServerLocator(urlSession: server.urlSession, nearby: { [] })
        let account = AccountModel(
            credentialStore: store,
            servers: ServerFinder(defaults: defaults, locator: locator),
            recentSearches: RecentSearchesStore(defaults: defaults),
            locator: locator,
            makeClient: { [cache, savedAnswers] in
                JellyfinClient(session: $0, urlSession: server.urlSession, artworkCache: cache, savedAnswers: savedAnswers)
            }
        )
        return (account, PicturePreparer(account: account, filterStore: LibraryFilterStore(defaults: defaults), pause: .milliseconds(20)))
    }

    private static func item(_ id: String, library: String? = nil) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: ["Primary": "tag"], backdropImageTags: nil, userData: nil, collectionType: library
        )
    }
}
