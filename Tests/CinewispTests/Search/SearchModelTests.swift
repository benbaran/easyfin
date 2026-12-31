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

    private func signedInAppState(server: StubServer) throws -> AppState {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        return AppState(credentialStore: store) { server.client(for: $0) }
    }
}
