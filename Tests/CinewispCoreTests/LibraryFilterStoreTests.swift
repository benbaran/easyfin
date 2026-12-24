@testable import CinewispCore
import Foundation
import Testing

@Suite
struct LibraryFilterStoreTests {
    @Test
    func remembersFiltersPerLibrary() throws {
        let suiteName = "CinewispLibraryFilters.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let store = LibraryFilterStore(defaults: defaults)
        let filters = LibraryFilters(
            sort: .year,
            watch: .unwatched,
            favoritesOnly: true,
            genre: "Adventure",
            studio: "Cinewisp Studios",
            year: 2025,
            collectionsOnly: true
        )

        store.save(filters, for: "movies")
        #expect(store.load(for: "movies") == filters)
        #expect(store.load(for: "shows") == .defaults)

        store.clear(for: "movies")
        #expect(store.load(for: "movies") == .defaults)
    }
}
