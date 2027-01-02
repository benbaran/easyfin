@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct SearchModelTests {
    private let model = SearchModel()

    @Test
    func groupsResultsByKindInDisplayOrder() async throws {
        let appState = try signedInAppState(server: StubServer { request in
            let query = request.url?.query() ?? ""
            if query.contains("includeItemTypes=Movie&") || query.hasSuffix("includeItemTypes=Movie") {
                return .init(json: StubServer.items(["Harbor"]))
            }
            if query.contains("includeItemTypes=Episode") {
                return .init(json: StubServer.items(["Pilot"], type: "Episode"))
            }
            return .init(json: StubServer.items([]))
        })
        await model.search(for: "ar", appState: appState)
        #expect(model.groupsWithResults == [.movies, .episodes])
        #expect(!model.isSearching)
        #expect(!model.needsSearch(for: "ar"))
        #expect(model.needsSearch(for: "art"))

        await model.search(for: "", appState: appState)
        #expect(model.groupsWithResults.isEmpty)
        #expect(model.searchedTerm.isEmpty)
    }

    @Test
    func oneFailedKindKeepsTheOtherResults() async throws {
        let appState = try signedInAppState(server: StubServer { request in
            request.url?.query()?.contains("Series") == true
                ? .init(status: 500)
                : .init(json: StubServer.items(["Harbor"]))
        })
        await model.search(for: "harbor", appState: appState)
        #expect(!model.groupsWithResults.contains(.shows))
        #expect(model.groupsWithResults.contains(.movies))
        #expect(model.errorMessage != nil)
        #expect(model.needsSearch(for: "harbor"))
    }

    @Test
    func searchesWhatWasSavedWithoutAConnection() async throws {
        let savedAnswers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        let server = StubServer { _ in .init(json: StubServer.items(["Harbor", "Lighthouse"])) }
        let appState = try signedInAppState(server: server, savedAnswers: savedAnswers)
        _ = try await appState.client?.itemPage(parentID: "movies")

        server.reply = { _ in .init(failure: URLError(.cannotConnectToHost)) }
        await model.search(for: "har", appState: appState)
        #expect(model.pager(for: .movies).items.map(\.id) == ["Harbor"])
        #expect(model.isOutOfDate)
        // The note says so already.
        #expect(model.errorMessage == nil)

        // Another word doesn't show what the last one found.
        await model.search(for: "xyz", appState: appState)
        #expect(model.groupsWithResults.isEmpty)
        #expect(!model.isOutOfDate)
        #expect(model.errorMessage != nil)

        // Coming back to the results asks the library again.
        await model.search(for: "har", appState: appState)
        #expect(model.needsSearch(for: "har"))
        server.reply = { _ in .init(json: StubServer.items(["Harbor"])) }
        await model.search(for: "har", appState: appState)
        #expect(!model.isOutOfDate)
        #expect(!model.needsSearch(for: "har"))
        await savedAnswers.removeAll()
    }

    private func signedInAppState(server: StubServer, savedAnswers: SavedAnswers? = nil) throws -> AppState {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        return AppState.forTest(store: store, server: server, savedAnswers: savedAnswers)
    }
}
