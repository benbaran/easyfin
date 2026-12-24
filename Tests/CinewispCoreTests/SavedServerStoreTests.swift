@testable import CinewispCore
import Foundation
import Testing

@Suite
struct SavedServerStoreTests {
    @Test
    func remembersSortsAndDeduplicatesServers() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        #expect(store.load().isEmpty)
        store.remember(DiscoveredServer(
            id: "older",
            name: "Older",
            address: try #require(URL(string: "http://older.local:8096")),
            version: "10"
        ))
        store.remember(DiscoveredServer(
            id: "newer",
            name: "Newer",
            address: try #require(URL(string: "http://newer.local:8096")),
            version: "10"
        ))
        #expect(store.load().map(\.id) == ["newer", "older"])

        store.remember(DiscoveredServer(
            id: "older",
            name: "Renamed",
            address: try #require(URL(string: "http://older.local:8096")),
            version: "11"
        ))
        let saved = store.load()
        #expect(saved.map(\.id) == ["older", "newer"])
        #expect(saved.first?.name == "Renamed")
    }

    @Test
    func loadsExistingSavedServersAndDiscoveryState() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let server = SavedServer(
            id: "existing",
            name: "Home",
            address: try #require(URL(string: "https://home.example"))
        )
        defaults.set(try JSONEncoder().encode([server]), forKey: "easyfin.savedServers")
        defaults.set(true, forKey: "easyfin.initialDiscoveryAttempted.v2")

        #expect(store.load() == [server])
        #expect(!store.shouldAttemptInitialDiscovery())
    }

    @Test
    func forgetsServerAndRecoversFromMalformedStorage() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.set(Data("not-json".utf8), forKey: "easyfin.savedServers")
        #expect(store.load().isEmpty)

        store.remember(DiscoveredServer(
            id: "server",
            name: "Server",
            address: try #require(URL(string: "http://server.local:8096")),
            version: nil
        ))
        let saved = try #require(store.load().first)
        store.forget(saved)
        #expect(store.load().isEmpty)
    }

    @Test
    func keepsDiscoveredServersAcrossStoreInstancesWithoutEvictingOlderOnes() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        for index in 0..<12 {
            store.rememberDiscovered(DiscoveredServer(
                id: "server-\(index)",
                name: "Server \(index)",
                address: try #require(URL(string: "http://server-\(index).local:8096")),
                version: nil
            ))
        }

        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let reloaded = SavedServerStore(defaults: defaults).load()
        #expect(Set(reloaded.map(\.id)) == Set((0..<12).map { "server-\($0)" }))
    }

    @Test
    func discoveringAgainPreservesTheLastConnectionTime() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let address = try #require(URL(string: "http://server.local:8096"))
        store.remember(DiscoveredServer(id: "server", name: "Original", address: address, version: nil))
        let connectedAt = try #require(store.load().first?.lastConnected)

        store.rememberDiscovered(DiscoveredServer(id: "server", name: "Renamed", address: address, version: nil))
        let saved = try #require(store.load().first)
        #expect(saved.name == "Renamed")
        #expect(saved.lastConnected == connectedAt)
    }

    @Test
    func attemptsInitialDiscoveryOnlyOnce() {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        #expect(store.shouldAttemptInitialDiscovery())
        store.markInitialDiscoveryAttempted()
        #expect(!store.shouldAttemptInitialDiscovery())
    }

    @Test
    func retriesInitialDiscoveryAfterDiscoveryUpgrade() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.set(true, forKey: "easyfin.initialDiscoveryAttempted")

        #expect(store.shouldAttemptInitialDiscovery())
    }

    private func makeStore() -> (SavedServerStore, String) {
        let suiteName = "CinewispTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Unable to create isolated user defaults.")
        }
        return (SavedServerStore(defaults: defaults), suiteName)
    }
}
