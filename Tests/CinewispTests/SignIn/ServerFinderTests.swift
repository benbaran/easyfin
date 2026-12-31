@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct ServerFinderTests {
    @Test
    func rememberedServersReturnAfterARelaunchWithTheLatestFirst() throws {
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        let finder = ServerFinder(defaults: defaults)
        #expect(finder.saved.isEmpty)
        finder.remember(try server("cabin"))
        finder.remember(try server("home"))
        #expect(finder.saved.map(\.id) == ["home", "cabin"])
        #expect(ServerFinder(defaults: defaults).saved.map(\.id) == ["home", "cabin"])
    }

    @Test
    func anUnusableAddressIsRejectedWithoutSearching() async throws {
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        let finder = ServerFinder(defaults: defaults)
        await #expect(throws: JellyfinClientError.invalidServerURL) { try await finder.resolve("") }
        #expect(finder.discovered.isEmpty)
    }

    @Test
    func aSecureAddressIsFoundWithoutTypingHTTPS() async throws {
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        let server = StubServer { request in
            request.url?.scheme == "https" && request.url?.port == nil
                ? .init(json: #"{"Id":"server","ServerName":"Home","Version":"\#(request.url?.host() == "old.test" ? "10.8.13" : "12.4.0")"}"#)
                : .init(status: 503)
        }
        let finder = ServerFinder(defaults: defaults, locator: ServerLocator(urlSession: server.urlSession, nearby: { [] }))
        #expect(try await finder.resolve("media.test").address.absoluteString == "https://media.test")
        await #expect(throws: JellyfinClientError.serverTooOld) { try await finder.resolve("old.test") }
        #expect(finder.discovered.map(\.id) == ["server"])
    }

    private func server(_ name: String) throws -> DiscoveredServer {
        DiscoveredServer(
            id: name, name: name, address: try #require(URL(string: "http://\(name).test:8096")), version: nil
        )
    }
}
