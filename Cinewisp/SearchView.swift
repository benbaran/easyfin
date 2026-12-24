import SwiftUI

struct SearchView: View {
    @Environment(AppState.self) private var appState
    @State private var query = ""
    @State private var results: [JellyfinItem] = []
    @State private var errorMessage: String?
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    LoadingStateView("Searching...")
                } else if let errorMessage {
                    PrimaryErrorView(
                        title: "Search didn't finish",
                        message: errorMessage
                    ) {
                        Task { await search() }
                    }
                } else if results.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "Find something to watch" : "No results",
                        systemImage: "magnifyingglass"
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth), spacing: 20)], spacing: 24) {
                            ForEach(results) { item in
                                NavigationLink(value: item) {
                                    ItemCard(item: item, client: appState.client)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding()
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
                    results = []
                    errorMessage = nil
                }
            }
            .cinewispNavigationDestination()
        }
    }

    private func search() async {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            results = try await appState.client?.items(searchTerm: query) ?? []
            errorMessage = nil
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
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
