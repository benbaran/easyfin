@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing
import UIKit

@MainActor
struct PicturePreparerTests {
    private let folder: URL
    private let cache: ArtworkCache
    nonisolated private static let picture = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).pngData { _ in }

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
            preparer.prepareLibraries([Self.item("movies")])
            #expect(await eventually { server.requestedPaths.contains("/Items/film/Images/Primary") })
            #expect(await isIdle(server))
        }
        #expect(server.requestedPaths == ["/Items", "/Items/film/Images/Primary"])
        await cache.removeAll()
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
        try? await Task.sleep(for: .milliseconds(300))
        return server.requestedPaths.count == count
    }

    private func makePreparer(server: StubServer) throws -> (AccountModel, PicturePreparer) {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        let defaults = try #require(UserDefaults(suiteName: "PicturePreparerTests.\(UUID().uuidString)"))
        let locator = ServerLocator(urlSession: server.urlSession, nearby: { [] })
        let account = AccountModel(
            credentialStore: store,
            servers: ServerFinder(defaults: defaults, locator: locator),
            recentSearches: RecentSearchesStore(defaults: defaults),
            locator: locator,
            makeClient: { [cache] in JellyfinClient(session: $0, urlSession: server.urlSession, artworkCache: cache) }
        )
        return (account, PicturePreparer(account: account, filterStore: LibraryFilterStore(defaults: defaults), pause: .milliseconds(20)))
    }

    private static func item(_ id: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: ["Primary": "tag"], backdropImageTags: nil, userData: nil
        )
    }
}
