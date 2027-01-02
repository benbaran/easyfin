import SwiftUI

/// Results for what's in the toolbar's search field, while someone types.
struct MacSearchView: View {
    @Environment(AppState.self) private var appState
    @Bindable var navigation: MacNavigation
    @State private var model = SearchModel()

    var body: some View {
        let term = navigation.searchTerm
        Group {
            if !model.groupsWithResults.isEmpty {
                results
            } else if let message = model.errorMessage {
                PrimaryErrorView(title: "Search didn't finish", message: message) {
                    Task { await model.search(for: term, appState: appState) }
                }
            } else if model.isSearching || model.searchedTerm != term {
                LoadingStateView("Searching…")
            } else {
                MessageView("No results", systemImage: "magnifyingglass", message: "Check the spelling or try fewer words.")
            }
        }
        .mainTitle("Search")
        .task(id: term) {
            guard model.needsSearch(for: term) else { return }
            try? await Task.sleep(for: .milliseconds(300))
            // Typing again stops this search, along with any requests it started.
            guard !Task.isCancelled else { return }
            await model.search(for: term, appState: appState)
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                ForEach(model.groupsWithResults) { group in
                    PagedCardGrid(
                        title: group.title,
                        pager: model.pager(for: group),
                        showsEverything: model.groupsWithResults.count == 1
                    ) { item in
                        NavigationLink(value: item) {
                            MediaCard(item: item, client: appState.client, fillsWidth: true)
                        }
                        .cardButton()
                        .itemMenu(item)
                        .accessibilityIdentifier("search-result-\(item.id)")
                    }
                    .id("\(group.id)-\(model.searchedTerm)")
                }
            }
            .padding(.vertical, Style.topSpacing)
        }
        .notesSavedItems(model.isOutOfDate) { await model.search(for: navigation.searchTerm, appState: appState) }
    }
}
