@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Tests that need the whole app, because several of its models work together. Each has sign-ins and settings of its own.
@MainActor
protocol WholeAppTests {
    var store: CredentialStore { get }
}

extension WholeAppTests {
    func item(_ id: String, type: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }

    func homeServer() -> StubServer {
        StubServer { request in
            request.url?.path.hasSuffix("Views") == true
                ? .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
                : .init(json: StubServer.items([]))
        }
    }

    func makeAppState(server: StubServer) throws -> AppState {
        AppState.forTest(store: store, server: server)
    }
}
