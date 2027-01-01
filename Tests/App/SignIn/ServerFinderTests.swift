@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct ServerFinderTests {
    @Test
    func rememberedServersReturnAfterARelaunchWithTheLatestFirst() throws {
        let defaults = MemoryDefaults()
        let first = finder(defaults: defaults)
        #expect(first.saved.isEmpty)
        first.remember(try server("cabin"))
        first.remember(try server("home"))
        #expect(first.saved.map(\.id) == ["home", "cabin"])
        #expect(finder(defaults: defaults).saved.map(\.id) == ["home", "cabin"])
    }

    @Test
    func anUnusableAddressIsRejectedWithoutSearching() async throws {
        let defaults = MemoryDefaults()
        let finder = self.finder(defaults: defaults)
        await #expect(throws: JellyfinClientError.invalidServerURL) { try await finder.resolve("") }
        #expect(finder.discovered.isEmpty)
    }

    @Test
    func aSecureAddressIsFoundWithoutTypingHTTPS() async throws {
        let defaults = MemoryDefaults()
        let server = StubServer { request in
            request.url?.scheme == "https" && request.url?.port == nil
                ? .init(json: #"{"Id":"server","ServerName":"Home","Version":"\#(request.url?.host() == "old.test" ? "10.8.13" : "12.4.0")"}"#)
                : .init(status: 503)
        }
        let finder = self.finder(server, defaults: defaults)
        #expect(try await finder.resolve("media.test").address.absoluteString == "https://media.test")
        await #expect(throws: JellyfinClientError.serverTooOld) { try await finder.resolve("old.test") }
        #expect(finder.discovered.map(\.id) == ["server"])
    }

    @Test
    func aRememberedLibraryStaysWhileItDoesNotAnswer() async throws {
        let defaults = MemoryDefaults()
        finder(defaults: defaults).remember(try server("home"))

        let away = finder(defaults: defaults)
        guard case .problem = await away.search(automatic: true) else {
            Issue.record("Nothing answered, so nothing was found.")
            return
        }
        #expect(away.saved.map(\.id) == ["home"])
        #expect(away.suggestion == nil)
        #expect(!away.isSearching)
    }

    /// Searching the network can find nothing or not be allowed, which doesn't matter for a library that answers.
    @Test(arguments: [true, false])
    func aRememberedLibraryIsOfferedWithoutSearchingTheNetwork(isAllowed: Bool) async throws {
        let defaults = MemoryDefaults()
        finder(defaults: defaults).remember(try server("home"))

        let answering = StubServer { _ in .init(json: #"{"Id":"home","ServerName":"Home","Version":"12.4.0"}"#) }
        let back = finder(answering, defaults: defaults) {
            guard isAllowed else { throw JellyfinClientError.transport("Not allowed") }
            return []
        }
        #expect(await back.search(automatic: true) == .found)
        #expect(back.suggestion?.id == "home")
    }

    private func finder(
        _ server: StubServer = StubServer { _ in .init(status: 503) },
        defaults: UserDefaults,
        nearby: @escaping @Sendable () async throws -> [DiscoveredServer] = { [] }
    ) -> ServerFinder {
        ServerFinder(defaults: defaults, locator: ServerLocator(urlSession: server.urlSession, nearby: nearby))
    }

    private func server(_ name: String) throws -> DiscoveredServer {
        DiscoveredServer(
            id: name, name: name, address: try #require(URL(string: "http://\(name).test:8096")), version: nil
        )
    }
}
