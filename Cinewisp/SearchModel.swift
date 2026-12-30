import CinewispCore
import Observation

/// Searches each kind of item separately, so a long list of episodes can't hide a movie.
@MainActor
@Observable
final class SearchModel {
    private let groups: [SearchGroup]
    private let pagers: [SearchGroup: ItemPager]
    private(set) var searchedTerm = ""

    init(groups: [SearchGroup] = SearchGroup.allCases) {
        self.groups = groups
        pagers = Dictionary(uniqueKeysWithValues: groups.map { ($0, ItemPager()) })
    }

    var groupsWithResults: [SearchGroup] { groups.filter { !pager(for: $0).items.isEmpty } }
    var isSearching: Bool { pagers.values.contains { $0.isLoading } }
    var errorMessage: String? { groups.lazy.compactMap { self.pager(for: $0).errorMessage }.first }

    func pager(for group: SearchGroup) -> ItemPager {
        guard let pager = pagers[group] else {
            preconditionFailure("Every search group has its own pager.")
        }
        return pager
    }

    /// Finished searches aren't repeated, so coming back from an item keeps the results in place.
    func needsSearch(for term: String) -> Bool {
        term != searchedTerm || isSearching || errorMessage != nil
    }

    func search(for term: String, appState: AppState) async {
        guard !term.isEmpty else {
            clear()
            return
        }
        searchedTerm = term
        await withTaskGroup(of: Void.self) { tasks in
            for group in groups {
                let pager = pager(for: group)
                tasks.addTask {
                    await pager.load(appState: appState, reset: true) { startIndex, limit in
                        if let samples = AppState.samples {
                            return samples.search(term, group: group, startIndex: startIndex, limit: limit)
                        }
                        guard let client = appState.client else { throw CancellationError() }
                        return try await client.itemPage(
                            searchTerm: term,
                            itemTypes: group.itemTypes,
                            startIndex: startIndex,
                            limit: limit
                        )
                    }
                }
            }
        }
    }

    private func clear() {
        searchedTerm = ""
        pagers.values.forEach { $0.clear() }
    }
}
