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
    func keepsEveryAddressOfAServer() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let first = try #require(URL(string: "http://192.0.2.1:8096"))
        let second = try #require(URL(string: "http://192.0.2.2:8096"))
        let away = try #require(URL(string: "https://away.example"))

        store.remember(DiscoveredServer(id: "home", name: "Home", address: first, version: nil))
        store.setAwayAddress(away, for: "home")
        store.rememberDiscovered(DiscoveredServer(id: "home", name: "Home", address: second, version: nil))
        #expect(store.server(at: first)?.addresses == [second, away, first])
        #expect(store.server(at: away)?.id == "home")

        store.rememberDiscovered(DiscoveredServer(id: "home", name: "Home", address: first, version: nil))
        store.setAwayAddress(nil, for: "home")
        #expect(store.load().first?.addresses == [first, second])

        // A different server that took over an address starts fresh.
        store.remember(DiscoveredServer(id: "new", name: "New", address: first, version: nil))
        #expect(store.server(at: first)?.id == "new")
        #expect(store.load().first?.previousAddresses == nil)
    }

    @Test
    func onlyTheLatestAddressesAreKept() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        for number in 1...7 {
            let address = try #require(URL(string: "http://192.168.1.\(number):8096"))
            store.remember(DiscoveredServer(id: "home", name: "Home", address: address, version: nil))
        }
        let server = try #require(store.server(withID: "home"))
        #expect(server.address.host() == "192.168.1.7")
        #expect(server.previousAddresses?.compactMap { $0.host() } == ["192.168.1.6", "192.168.1.5", "192.168.1.4", "192.168.1.3"])
    }

    @Test
    func twoHomesCanUseTheSameAddress() throws {
        let (store, suiteName) = makeStore()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let address = try #require(URL(string: "http://192.168.1.5:8096"))
        let away = try #require(URL(string: "https://away.example"))
        store.remember(DiscoveredServer(id: "mine", name: "Mine", address: address, version: nil))
        store.setAwayAddress(away, for: "mine")
        store.remember(DiscoveredServer(id: "theirs", name: "Theirs", address: address, version: nil))
        #expect(store.server(withID: "mine")?.awayAddress == away)
        #expect(store.server(withID: "theirs")?.awayAddress == nil)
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

    private func makeStore() -> (SavedServerStore, String) {
        let suiteName = "CinewispTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Unable to create isolated user defaults.")
        }
        return (SavedServerStore(defaults: defaults), suiteName)
    }
}
