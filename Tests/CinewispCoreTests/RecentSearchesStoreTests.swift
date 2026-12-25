@testable import CinewispCore
import Foundation
import Testing

@Suite
struct RecentSearchesStoreTests {
    @Test
    func keepsTheNewestSearchesFirstWithoutRepeats() throws {
        try withStore { store, _ in
            for search in ["one", "two", "three", "four", "five", "  Two ", "six", "  "] {
                store.remember(search, forProfile: "ana")
            }
            #expect(store.searches(forProfile: "ana") == ["six", "Two", "five", "four", "three"])
        }
    }

    @Test
    func keepsProfilesApartAndForgetsThem() throws {
        try withStore { store, _ in
            store.remember("comedy", forProfile: "ana")
            store.remember("trains", forProfile: "ben")
            store.removeSearches(forProfile: "ana")
            #expect(store.searches(forProfile: "ana").isEmpty)
            #expect(store.searches(forProfile: "ben") == ["trains"])
            store.removeAll()
            #expect(store.searches(forProfile: "ben").isEmpty)
        }
    }

    @Test
    func startsFreshWhenSavedSearchesCannotBeRead() throws {
        try withStore { store, defaults in
            defaults.set(Data("damaged".utf8), forKey: "easyfin.recentSearches")
            #expect(store.searches(forProfile: "ana").isEmpty)
            store.remember("comedy", forProfile: "ana")
            #expect(store.searches(forProfile: "ana") == ["comedy"])
        }
    }

    private func withStore(_ body: (RecentSearchesStore, UserDefaults) throws -> Void) throws {
        let suiteName = "RecentSearchesTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try body(RecentSearchesStore(defaults: defaults), defaults)
    }
}
