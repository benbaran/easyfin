import SwiftUI

/// Finds titles for a playlist without leaving it. Choosing a title adds it right away.
struct PlaylistAddView: View {
    private static let typingPause = Duration.milliseconds(350)

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let playlist: JellyfinItem
    @State private var query = ""
    @State private var model = SearchModel(groups: [.movies, .shows, .episodes, .music, .videos])
    @State private var addedIDs: Set<String>
    @State private var addingID: String?
    @State private var errorMessage: String?

    /// - Parameter items: What the playlist already has, which can't be added twice.
    init(playlist: JellyfinItem, items: [JellyfinItem]) {
        self.playlist = playlist
        _addedIDs = State(initialValue: Set(items.map(\.id)))
    }

    var body: some View {
        NavigationStack {
            Group {
                if !model.groupsWithResults.isEmpty || (model.searchedTerm.isEmpty && !suggestions.isEmpty) {
                    choices
                } else if model.isSearching {
                    LoadingStateView("Searching…")
                } else if let errorMessage = model.errorMessage {
                    PrimaryErrorView(title: "Search didn't finish", message: errorMessage) {
                        Task { await model.search(for: term, appState: appState) }
                    }
                } else if model.searchedTerm.isEmpty {
                    ContentUnavailableView("Search for something to add", systemImage: "magnifyingglass")
                } else {
                    ContentUnavailableView(
                        "No results",
                        systemImage: "magnifyingglass",
                        description: Text("Check the spelling or try fewer words.")
                    )
                }
            }
            .screenTitle("Add to \(playlist.name)")
#if os(iOS)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Movies, shows, music"
            )
            .keepsToolbarWhileSearching()
#else
            .searchable(text: $query, prompt: "Movies, shows, music")
#endif
            .task(id: term) {
                guard model.needsSearch(for: term) else { return }
                if !term.isEmpty {
                    try? await Task.sleep(for: Self.typingPause)
                }
                guard !Task.isCancelled, model.needsSearch(for: term) else { return }
                await model.search(for: term, appState: appState)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("finishAddingButton")
                }
            }
        }
    }

    private var choices: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                if let errorMessage {
                    MessageLabel(message: errorMessage)
                        .padding(.horizontal, Style.margin)
                }
                if model.searchedTerm.isEmpty {
                    CardGrid(title: "Suggestions") {
                        ForEach(suggestions) { choice($0) }
                    }
                } else {
                    ForEach(model.groupsWithResults) { group in
                        PagedCardGrid(
                            title: group.title,
                            pager: model.pager(for: group),
                            showsEverything: model.groupsWithResults.count == 1
                        ) {
                            choice($0)
                        }
                    }
                }
            }
            .padding(.vertical)
        }
    }

    private func choice(_ item: JellyfinItem) -> some View {
        let isAdded = addedIDs.contains(item.id)
        return Button {
            Task { await add(item) }
        } label: {
            MediaCard(item: item, client: appState.client, fillsWidth: true, addedState: isAdded)
        }
        .cardButton()
        .disabled(addingID != nil)
        .accessibilityValue(isAdded ? "Added" : "")
        .accessibilityHint(isAdded ? "" : "Adds this to \(playlist.name)")
        .accessibilityIdentifier("add-\(item.id)")
    }

    private var term: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// New and recommended titles, each once.
    private var suggestions: [JellyfinItem] {
        var known: Set<String> = []
        return (appState.home.latestItems + appState.home.recommendedItems)
            .filter { $0.canBeInPlaylist && known.insert($0.id).inserted }
    }

    private func add(_ item: JellyfinItem) async {
        guard addingID == nil, !addedIDs.contains(item.id) else { return }
        addingID = item.id
        defer { addingID = nil }
        do {
            try await appState.playlists.add(item, to: playlist)
            addedIDs.insert(item.id)
            errorMessage = nil
        } catch {
            errorMessage = appState.presentableMessage(for: error)
        }
    }
}
