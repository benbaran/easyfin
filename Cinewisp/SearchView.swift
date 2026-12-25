import SwiftUI

struct SearchView: View {
    @Environment(AppState.self) private var appState
    @State private var query = ""
    @State private var pager = ItemPager()

    var body: some View {
        NavigationStack {
            Group {
                if pager.isLoading {
                    LoadingStateView("Searching...")
                } else if let errorMessage = pager.errorMessage {
                    PrimaryErrorView(
                        title: "Search didn't finish",
                        message: errorMessage
                    ) {
                        Task { await search() }
                    }
                } else if pager.items.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "Find something to watch" : "No results",
                        systemImage: "magnifyingglass"
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth), spacing: 20)], spacing: 24) {
                            ForEach(pager.items) { item in
                                NavigationLink(value: item) {
                                    ItemCard(item: item, client: appState.client)
                                }
                                .buttonStyle(.plain)
                                .loadsMore(from: pager, after: item, appState: appState)
                            }
                        }
                        .padding()
                        PageFooter(pager: pager)
                    }
                }
            }
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Movies, shows, episodes")
            .onSubmit(of: .search) {
                Task { await search() }
            }
            .onChange(of: query) { _, newValue in
                if newValue.isEmpty {
                    pager.clear()
                }
            }
            .cinewispNavigationDestination()
        }
    }

    private func search() async {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let term = query
        await pager.load(appState: appState, reset: true) { startIndex, limit in
            guard let client = appState.client else { throw CancellationError() }
            return try await client.itemPage(searchTerm: term, startIndex: startIndex, limit: limit)
        }
    }

    private var cardWidth: CGFloat {
#if os(tvOS)
        260
#else
        140
#endif
    }
}
