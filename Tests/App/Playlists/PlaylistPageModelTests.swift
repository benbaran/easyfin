@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PlaylistPageModelTests: WholeAppTests {
    let store = CredentialStore(dataStore: MemoryCredentials())
    private let page = PlaylistPageModel(playlist: JellyfinItem(
        id: "list", name: "Party", type: "Playlist", overview: nil, productionYear: nil,
        runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
    ))

    /// The same song is first and last.
    private nonisolated static let entries = """
    {"Items":[
    {"Id":"song","Name":"Song","Type":"Audio","PlaylistItemId":"first"},
    {"Id":"film","Name":"Film","Type":"Movie","PlaylistItemId":"middle"},
    {"Id":"song","Name":"Song","Type":"Audio","PlaylistItemId":"last"}
    ],"TotalRecordCount":3}
    """

    @Test
    func removingASongThatIsInTheListTwiceKeepsTheOtherOne() async throws {
        let removed = Uses()
        let appState = try await opened(server: StubServer { request in
            guard request.httpMethod == "DELETE" else { return .init(json: Self.entries) }
            removed.add(request.url?.query() ?? "")
            return .init()
        })
        await page.remove(try #require(page.items.last), appState: appState)
        #expect(entryIDs == ["first", "middle"])
        #expect(removed.all.count == 1)
        #expect(removed.all.first?.contains("last") == true)
    }

    @Test
    func anEntryMovesFromWhereItIsNow() async throws {
        let moves = Uses()
        let appState = try await opened(server: StubServer { request in
            guard request.httpMethod == "POST" else { return .init(json: Self.entries) }
            moves.add(request.url?.path ?? "")
            return .init()
        })
        // What a menu that's still open holds on to.
        let last = try #require(page.items.last)
        await page.move(last, .up, appState: appState)
        #expect(entryIDs == ["first", "last", "middle"])
        await page.move(last, .up, appState: appState)
        #expect(entryIDs == ["last", "first", "middle"])
        #expect(moves.all.map { $0.suffix(7) } == ["/Move/1", "/Move/0"])

        #expect(!page.canMove(last, .up))
        #expect(page.canMove(last, .down))
        await page.move(last, .up, appState: appState)
        #expect(moves.all.count == 2)
    }

    @Test
    func aSecondChangeWaitsForTheFirstToFinish() async throws {
        let gate = Gate()
        let deletions = Uses()
        let appState = try await opened(server: StubServer { request in
            guard request.httpMethod == "DELETE" else { return .init(json: Self.entries) }
            deletions.add("deletion")
            return .init(gate: gate)
        })
        let first = try #require(page.items.first)
        let removing = Task { await page.remove(first, appState: appState) }
        #expect(await eventually { gate.isReached })
        await page.remove(first, appState: appState)
        gate.open()
        await removing.value
        #expect(deletions.all.count == 1)
        #expect(entryIDs == ["middle", "last"])
    }

    @Test
    func aFailedChangeKeepsEverythingAndExplains() async throws {
        let appState = try await opened(server: StubServer { request in
            request.httpMethod == "GET" ? .init(json: Self.entries) : .init(status: 500)
        })
        let first = try #require(page.items.first)
        await page.remove(first, appState: appState)
        #expect(page.errorMessage != nil)
        await page.move(first, .down, appState: appState)
        #expect(await !page.delete(appState: appState))
        #expect(entryIDs == ["first", "middle", "last"])

        // Loading again clears the message.
        await page.load(appState: appState)
        #expect(page.errorMessage == nil)
    }

    private var entryIDs: [String] { page.items.map(\.entryID) }

    private func opened(server: StubServer) async throws -> AppState {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: server)
        await page.load(appState: appState)
        #expect(page.items.count == 3)
        return appState
    }
}
