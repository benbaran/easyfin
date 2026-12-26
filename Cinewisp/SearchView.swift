import Observation
import SwiftUI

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
#if os(iOS)
            // Always in view. An iPad would otherwise shrink it to a small icon.
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Movies, shows, music"
            )
#else
            .searchable(text: $query, prompt: "Movies, shows, music")
#endif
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
                        CardGrid(title: "Suggestions") {
                            ForEach(items) { item in
                                NavigationLink(value: item) {
                                    MediaCard(item: item, client: appState.client, fillsWidth: true)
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
                .quietButton()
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
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                if let errorMessage = model.errorMessage {
                    VStack(alignment: .leading, spacing: Style.spacing) {
                        Text("Some results are missing. \(errorMessage)")
                            .foregroundStyle(Style.detail)
                        Button("Try Again") {
                            Task { await model.search(for: term, appState: appState) }
                        }
                        .quietButton()
                    }
                    .padding(.horizontal, Style.margin)
                }
                ForEach(model.groupsWithResults) { group in
                    PagedCardGrid(
                        title: group.title,
                        pager: model.pager(for: group),
                        showsEverything: model.groupsWithResults.count == 1
                    ) { item in
                        Button {
                            // The name is easier to recognize later than a half-typed word.
                            remember(item.name)
                            path.append(item)
                        } label: {
                            MediaCard(item: item, client: appState.client, fillsWidth: true)
                        }
                        .cardButton()
                        .itemMenu(item)
                        .accessibilityIdentifier("search-result-\(item.id)")
                    }
                    // A new search starts with a few rows again.
                    .id("\(group.id)-\(model.searchedTerm)")
                }
            }
            .padding(.vertical)
        }
    }
}
