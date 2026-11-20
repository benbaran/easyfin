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
                    ProgressView("Searching...")
                } else if let errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                        Text("Search failed")
                            .font(.headline)
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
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
            .navigationDestination(for: JellyfinItem.self) { item in
                if item.isPlayable {
                    ItemDetailView(item: item)
                } else {
                    ItemListView(title: item.name, parentID: item.id)
                }
            }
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
            errorMessage = error.localizedDescription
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
