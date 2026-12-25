@testable import Cinewisp
import Foundation
import Testing

@MainActor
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

    private func server(_ name: String) throws -> DiscoveredServer {
        DiscoveredServer(
            id: name, name: name, address: try #require(URL(string: "http://\(name).test:8096")), version: nil
        )
    }
}
