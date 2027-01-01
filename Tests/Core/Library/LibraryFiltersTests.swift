@testable import CinewispCore
import Foundation
import Testing

@Suite
struct LibraryFiltersTests {
    @Test
    func remembersFiltersPerLibrary() throws {
        let defaults = MemoryDefaults()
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
