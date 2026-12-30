import SwiftUI

struct BrowseView: View {
    @Environment(AppState.self) private var appState
    @State private var genres: [String] = []
#if os(tvOS)
    @FocusState private var focusedLibraryID: String?
#endif

    var body: some View {
        NavigationStack {
            Group {
                if appState.home.libraries.isEmpty, let error = appState.home.librariesErrorMessage {
                    PrimaryErrorView(
                        title: "Couldn't load your library",
                        message: error
                    ) {
                        Task { await appState.home.loadLibraries() }
                    }
                } else if appState.home.libraries.isEmpty, appState.home.hasLoadedLibraries {
                    EmptyLibraryView {
                        Task { await appState.home.loadLibraries() }
                    }
                } else if appState.home.libraries.isEmpty {
                    LoadingStateView("Loading your library…")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                            CardColumns(width: Style.libraryWidth, spacing: Style.cardSpacing) {
                                ForEach(appState.home.libraries) { library in
                                    NavigationLink(value: library) {
                                        LibraryCard(library: library, fillsWidth: true)
                                    }
                                    .cardButton()
                                    .accessibilityIdentifier("browse-library-\(library.id)")
#if os(tvOS)
                                    .focused($focusedLibraryID, equals: library.id)
#endif
                                }
                            }
#if os(tvOS)
                            .focusSection()
                            // Otherwise the remote enters at whichever library is closest.
                            .defaultFocus($focusedLibraryID, appState.home.libraries.first?.id, priority: .userInitiated)
#endif
                            genreChoices
                        }
                        .padding(.horizontal, Style.margin)
                        .padding(.top, Style.topSpacing)
                        .padding(.bottom)
                    }
                }
            }
            .mainTitle("Browse")
            .cinewispNavigationDestination()
#if os(tvOS)
            .defaultFocus($focusedLibraryID, appState.home.libraries.first?.id)
#endif
            .task {
                if appState.home.libraries.isEmpty, !appState.home.isLoading {
                    await appState.home.loadLibraries()
                }
                await loadGenres()
            }
        }
    }

    @ViewBuilder
    private var genreChoices: some View {
        if !genres.isEmpty {
            VStack(alignment: .leading, spacing: Style.headingSpacing) {
                SectionTitle("Genres")
                CardColumns(width: Style.libraryWidth, spacing: Style.cardSpacing) {
                    ForEach(genres, id: \.self) { genre in
                        NavigationLink(value: CinewispPage.genre(genre)) {
                            Text(genre)
                                .font(.headline)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, minHeight: Style.buttonHeight)
                        }
                        .quietButton()
                        .accessibilityIdentifier("genre-\(genre)")
                    }
                }
            }
#if os(tvOS)
            .focusSection()
#endif
        }
    }

    /// Genres are a shortcut, so the screen works the same without them.
    private func loadGenres() async {
        if let samples = AppState.samples {
            genres = samples.filterOptions.genres
        } else if let found = try? await appState.client?.genres() {
            genres = found
        }
    }
}

struct MyListsView: View {
    @Environment(AppState.self) private var appState
    @State private var path = NavigationPath()
    @State private var isCreatingPlaylist = false
#if os(tvOS)
    @FocusState private var isNewPlaylistFocused: Bool
#endif

    var body: some View {
        NavigationStack(path: $path) {
            PageList {
                Section {
                    NavigationLink(value: CinewispPage.favorites) {
                        Label("Favorites", systemImage: "heart")
                    }
                    .accessibilityIdentifier("favorites-list")

                    NavigationLink(value: CinewispPage.collections) {
                        Label("Collections", systemImage: "rectangle.stack")
                    }
                    .accessibilityIdentifier("collections-list")
#if os(iOS)
                    NavigationLink(value: CinewispPage.downloads) {
                        Label("Downloads", systemImage: "arrow.down.circle")
                    }
                    .accessibilityIdentifier("downloads-list")
#endif
                }

                Section(titled: "Playlists") {
                    Button {
                        isCreatingPlaylist = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                    }
                    .accessibilityIdentifier("new-playlist-button")
#if os(tvOS)
                    .focused($isNewPlaylistFocused)
#endif

                    if appState.playlists.all.isEmpty {
                        Text("Create a playlist to keep related videos together.")
                            .foregroundStyle(Style.detail)
                    } else {
                        ForEach(appState.playlists.all) { playlist in
                            NavigationLink(value: playlist) {
                                Label(playlist.name, systemImage: Style.playlistSymbol)
                            }
                            .accessibilityIdentifier("playlist-\(playlist.id)")
                        }
                    }
                }
            }
            .alignedRows()
            .mainTitle("My Lists")
            .cinewispNavigationDestination()
#if os(tvOS)
            .defaultFocus($isNewPlaylistFocused, true)
#endif
            .newPlaylistPrompt(isPresented: $isCreatingPlaylist, playlists: appState.playlists)
            .task {
                if appState.playlists.all.isEmpty {
                    await appState.home.loadPlaylists()
                }
            }
        }
        .environment(\.navigationPath, $path)
    }
}
