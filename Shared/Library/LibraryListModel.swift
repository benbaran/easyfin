import CinewispCore
import Observation

/// The titles of a library, collection, genre, or season, and how someone sorted and filtered them.
@MainActor
@Observable
final class LibraryListModel {
    let parentID: String?
    let isSeason: Bool
    /// What the page always limits itself to, such as its genre. That isn't something to clear.
    let initialFilters: LibraryFilters
    let pager = ItemPager(startsLoading: true)
    private(set) var filters: LibraryFilters
    private(set) var filterOptions = LibraryFilterOptions.empty

    init(parentID: String?, initialFilters: LibraryFilters, isSeason: Bool) {
        self.parentID = parentID
        self.initialFilters = initialFilters
        self.isSeason = isSeason
        filters = initialFilters
    }

    var hasChosenFilters: Bool { filters != initialFilters }

    /// Only a whole library remembers its filters.
    private var remembersFilters: Bool { initialFilters == .defaults }
    private var storageID: String { parentID ?? "all-items" }

    func open(appState: AppState) async {
        if remembersFilters {
            filters = appState.choices.filters.load(for: storageID)
        }
        async let options: Void = loadFilterOptions(appState: appState)
        async let items: Void = load(appState: appState)
        _ = await (options, items)
    }

    func load(appState: AppState, reset: Bool = false) async {
        await pager.load(
            .library(id: parentID, filters: filters), appState: appState, reset: reset, cards: isSeason ? .episode : .poster
        )
    }

    func apply(_ filters: LibraryFilters, appState: AppState) async {
        self.filters = filters
        if remembersFilters {
            appState.choices.filters.save(filters, for: storageID)
        }
        await load(appState: appState, reset: true)
    }

    /// Without them, the menu still sorts.
    private func loadFilterOptions(appState: AppState) async {
        let account = appState.account
        if let options = try? await account.ask({ try await $0.filterOptions(parentID: self.parentID) }) {
            filterOptions = options
        } else {
            filterOptions = await account.recall { try await $0.filterOptions(parentID: self.parentID) } ?? .empty
        }
    }
}
