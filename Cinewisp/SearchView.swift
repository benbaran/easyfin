import Observation
import SwiftUI

/// Searches each kind of item separately, so a long list of episodes can't hide a movie.
@MainActor
@Observable
final class SearchModel {
    private let pagers = Dictionary(uniqueKeysWithValues: SearchGroup.allCases.map { ($0, ItemPager()) })
    private(set) var searchedTerm = ""

    var groupsWithResults: [SearchGroup] { SearchGroup.allCases.filter { !pager(for: $0).items.isEmpty } }
    var isSearching: Bool { pagers.values.contains { $0.isLoading } }
    var errorMessage: String? { SearchGroup.allCases.lazy.compactMap { self.pager(for: $0).errorMessage }.first }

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
            for group in SearchGroup.allCases {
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

struct SearchView: View {
    /// Long enough to skip searching for every letter, short enough to feel immediate.
    private static let typingPause = Duration.milliseconds(350)

    @Environment(AppState.self) private var appState
    @State private var query = ""
    @State private var model = SearchModel()
    @State private var path = NavigationPath()
    @State private var recentSearches: [String] = []
#if os(tvOS)
    @FocusState private var focusedSearch: String?
#endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !model.groupsWithResults.isEmpty {
                    results
                } else if model.isSearching {
                    LoadingStateView("Searching…")
                } else if let errorMessage = model.errorMessage {
                    PrimaryErrorView(
                        title: "Search didn't finish",
                        message: errorMessage
                    ) {
                        Task { await model.search(for: term, appState: appState) }
                    }
                } else if model.searchedTerm.isEmpty {
                    suggestions
                } else {
                    ContentUnavailableView(
                        "No results",
                        systemImage: "magnifyingglass",
                        description: Text("Check the spelling or try fewer words.")
                    )
                }
            }
            .mainTitle("Search")
            .searchable(text: $query, prompt: "Movies, shows, music")
            .onSubmit(of: .search) {
                remember(term)
                Task { await model.search(for: term, appState: appState) }
            }
            .task(id: term) {
                guard model.needsSearch(for: term) else { return }
                if !term.isEmpty {
                    try? await Task.sleep(for: Self.typingPause)
                }
                // Typing again stops this search, along with any requests it started.
                guard !Task.isCancelled, model.needsSearch(for: term) else { return }
                await model.search(for: term, appState: appState)
            }
            .cinewispNavigationDestination()
            .onChange(of: appState.account.revision, initial: true) {
                recentSearches = appState.account.searches
            }
        }
    }

    private var term: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func remember(_ search: String) {
        appState.account.rememberSearch(search)
        recentSearches = appState.account.searches
    }

    /// Something to choose before typing, which is slow on a TV remote.
    @ViewBuilder
    private var suggestions: some View {
        let home = appState.home
        let items = home.recommendedItems.isEmpty ? home.latestItems : home.recommendedItems
        if items.isEmpty && recentSearches.isEmpty {
            ContentUnavailableView("Find something to watch", systemImage: "magnifyingglass")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                    if !recentSearches.isEmpty {
                        recentSearchRow
                    }
                    if !items.isEmpty {
                        CardRow(title: "Suggestions") {
                            ForEach(items) { item in
                                NavigationLink(value: item) {
                                    MediaCard(item: item, client: appState.client)
                                }
                                .cardButton()
                                .itemMenu(item)
                                .accessibilityIdentifier("search-suggestion-\(item.id)")
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
        }
    }

    private var recentSearchRow: some View {
        CardRow {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Recent Searches")
#if os(iOS)
                Spacer(minLength: Style.spacing)
                clearSearchesButton
                    // The larger tap area shouldn't push the row down.
                    .padding(.vertical, -Style.spacing)
#endif
            }
        } cards: {
            ForEach(recentSearches, id: \.self) { search in
                Button {
                    query = search
                } label: {
                    Text(search)
                        .font(.subheadline)
                        .frame(minHeight: Style.buttonHeight)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("recent-search-\(search)")
#if os(tvOS)
                .focused($focusedSearch, equals: search)
#endif
            }
#if os(tvOS)
            // Beside the heading, the remote would reach this before the searches.
            clearSearchesButton
#endif
        }
#if os(tvOS)
        // Otherwise the remote enters this row at whichever button is closest, which can be Clear.
        .defaultFocus($focusedSearch, recentSearches.first, priority: .userInitiated)
#endif
    }

    private var clearSearchesButton: some View {
        Button {
            appState.account.clearSearches()
            recentSearches = []
        } label: {
            Text("Clear")
                .font(.subheadline)
                .frame(minHeight: Style.buttonHeight)
                .tapTarget()
        }
        .accessibilityLabel("Clear Recent Searches")
        .accessibilityIdentifier("clearRecentSearchesButton")
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Style.sectionSpacing) {
                if let errorMessage = model.errorMessage {
                    VStack(alignment: .leading, spacing: Style.spacing) {
                        Text("Some results are missing. \(errorMessage)")
                            .foregroundStyle(Style.detail)
                        Button("Try Again") {
                            Task { await model.search(for: term, appState: appState) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal)
                }
                ForEach(model.groupsWithResults) { group in
                    SearchResultsRow(group: group, pager: model.pager(for: group)) { item in
                        // The name is easier to recognize later than a half-typed word.
                        remember(item.name)
                        path.append(item)
                    }
                }
            }
            .padding(.vertical)
        }
    }
}

private struct SearchResultsRow: View {
    @Environment(AppState.self) private var appState
    let group: SearchGroup
    let pager: ItemPager
    let onOpen: (JellyfinItem) -> Void

    var body: some View {
        CardRow(title: group.title) {
            ForEach(pager.items) { item in
                Button {
                    onOpen(item)
                } label: {
                    MediaCard(item: item, client: appState.client)
                }
                .cardButton()
                .itemMenu(item)
                .accessibilityIdentifier("search-result-\(item.id)")
                .loadsMore(from: pager, after: item, appState: appState)
            }
            PageFooter(pager: pager)
        }
        .updates(pager, from: appState.actions)
    }
}
