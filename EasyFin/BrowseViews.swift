import SwiftUI

struct BrowseView: View {
    @Environment(AppState.self) private var appState
#if os(tvOS)
    @FocusState private var focusedLibraryID: String?
#endif

    var body: some View {
        NavigationStack {
            Group {
                if appState.libraries.isEmpty, let error = appState.errorMessage {
                    PrimaryErrorView(
                        title: "Couldn't load your library",
                        message: error
                    ) {
                        Task { await appState.loadLibraries() }
                    }
                } else if appState.libraries.isEmpty {
                    LoadingStateView("Loading your library...")
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(appState.libraries) { library in
                                NavigationLink(value: library) {
                                    ItemCard(item: library, client: appState.client)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("browse-library-\(library.id)")
#if os(tvOS)
                                .focused($focusedLibraryID, equals: library.id)
#endif
                            }
                        }
                        .padding()
#if os(tvOS)
                        .focusSection()
#endif
                    }
                }
            }
            .navigationTitle("Browse")
            .easyFinNavigationDestination()
#if os(tvOS)
            .defaultFocus($focusedLibraryID, appState.libraries.first?.id)
#endif
            .task {
                if appState.libraries.isEmpty {
                    await appState.loadLibraries()
                }
            }
        }
    }

    private var columns: [GridItem] {
#if os(tvOS)
        [GridItem(.adaptive(minimum: 320), spacing: 32)]
#else
        [GridItem(.adaptive(minimum: 150), spacing: 18)]
#endif
    }
}

struct MyListsView: View {
    @Environment(AppState.self) private var appState
    @State private var isCreatingPlaylist = false
#if os(tvOS)
    @FocusState private var isNewPlaylistFocused: Bool
#endif

    var body: some View {
        NavigationStack {
            List {
                Section("Favorites and Collections") {
                    NavigationLink {
                        ItemListView(
                            title: "Favorites",
                            initialFilters: LibraryFilters(favoritesOnly: true)
                        )
                    } label: {
                        Label("Favorites", systemImage: "heart.fill")
                    }
                    .accessibilityIdentifier("favorites-list")

                    NavigationLink {
                        ItemListView(
                            title: "Collections",
                            initialFilters: LibraryFilters(collectionsOnly: true)
                        )
                    } label: {
                        Label("Collections", systemImage: "rectangle.stack.fill")
                    }
                    .accessibilityIdentifier("collections-list")
                }

                Section {
                    Button {
                        isCreatingPlaylist = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("new-playlist-button")
#if os(tvOS)
                    .focused($isNewPlaylistFocused)
#endif

                    if appState.playlists.isEmpty {
                        Text("Create a playlist to keep related videos together.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.playlists) { playlist in
                            NavigationLink(value: playlist) {
                                Label(playlist.name, systemImage: "music.note.list")
                            }
                            .accessibilityIdentifier("playlist-\(playlist.id)")
                        }
                    }

                } header: {
                    Text("Playlists")
                }
            }
            .navigationTitle("My Lists")
            .easyFinNavigationDestination()
#if os(tvOS)
            .defaultFocus($isNewPlaylistFocused, true)
#endif
            .sheet(isPresented: $isCreatingPlaylist) {
                PlaylistNameView(title: "New Playlist", buttonTitle: "Create") { name in
                    try await appState.createPlaylist(named: name)
                }
            }
            .task {
                if appState.playlists.isEmpty {
                    await appState.loadPlaylists()
                }
            }
        }
    }
}

struct LoadingStateView: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        ProgressView(message)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PrimaryErrorView: View {
    let title: String
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text(title)
                .font(.title3.bold())
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: 560)
    }
}
