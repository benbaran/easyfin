import SwiftUI

struct BrowseView: View {
    @Environment(AppState.self) private var appState
#if os(tvOS)
    @FocusState private var focusedLibraryID: String?
#endif

    var body: some View {
        NavigationStack {
            Group {
                if appState.libraries.isEmpty, let error = appState.librariesErrorMessage {
                    PrimaryErrorView(
                        title: "Couldn't load your library",
                        message: error
                    ) {
                        Task { await appState.loadLibraries() }
                    }
                } else if appState.libraries.isEmpty, appState.hasLoadedLibraries {
                    EmptyLibraryView {
                        Task { await appState.loadLibraries() }
                    }
                } else if appState.libraries.isEmpty {
                    LoadingStateView("Loading your library...")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            NavigationLink {
                                MusicHomeView()
                            } label: {
                                Label("Music", systemImage: "music.note")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .accessibilityIdentifier("browse-music")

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
#if os(tvOS)
                                .focusSection()
#endif
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Browse")
            .cinewispNavigationDestination()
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

private enum MusicCategory {
    case artists
    case albums(artistID: String?)
    case songs(albumID: String?)
}

private struct MusicHomeView: View {
    var body: some View {
        List {
            NavigationLink {
                MusicListView(title: "Artists", category: .artists)
            } label: {
                Label("Artists", systemImage: "person.2")
            }
            .accessibilityIdentifier("music-artists")
            NavigationLink {
                MusicListView(title: "Albums", category: .albums(artistID: nil))
            } label: {
                Label("Albums", systemImage: "square.stack")
            }
            .accessibilityIdentifier("music-albums")
            NavigationLink {
                MusicListView(title: "Songs", category: .songs(albumID: nil))
            } label: {
                Label("Songs", systemImage: "music.note.list")
            }
            .accessibilityIdentifier("music-songs")
        }
        .navigationTitle("Music")
    }
}

private struct MusicListView: View {
    @Environment(AppState.self) private var appState
    let title: String
    let category: MusicCategory
    @State private var items: [JellyfinItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView("Loading music...")
            } else if let errorMessage {
                PrimaryErrorView(title: "Couldn't load your music", message: errorMessage) {
                    Task { await load() }
                }
            } else if items.isEmpty {
                ContentUnavailableView(
                    "No music here yet",
                    systemImage: "music.note",
                    description: Text("Add music to your library and try again.")
                )
            } else {
                List {
                    if case .songs = category {
                        Button {
                            appState.play(items[0], queue: items)
                        } label: {
                            Label("Play All", systemImage: "play.fill")
                        }
                        .accessibilityIdentifier("music-play-all")
                    }
                    ForEach(items) { item in
                        musicRow(item)
                    }
                }
            }
        }
        .navigationTitle(title)
        .task { await load() }
    }

    @ViewBuilder
    private func musicRow(_ item: JellyfinItem) -> some View {
        switch category {
        case .artists:
            NavigationLink {
                MusicListView(title: item.name, category: .albums(artistID: item.id))
            } label: {
                Label(item.name, systemImage: "person.fill")
            }
            .accessibilityIdentifier("music-artist-\(item.id)")
        case .albums:
            NavigationLink {
                MusicListView(title: item.name, category: .songs(albumID: item.id))
            } label: {
                musicLabel(item, symbol: "square.stack")
            }
            .accessibilityIdentifier("music-album-\(item.id)")
        case .songs:
            Button {
                appState.play(item, queue: items)
            } label: {
                musicLabel(item, symbol: "music.note")
            }
            .accessibilityIdentifier("music-song-\(item.id)")
        }
    }

    private func musicLabel(_ item: JellyfinItem, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(item.name)
                if let artists = item.artists, !artists.isEmpty {
                    Text(artists.joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: symbol)
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if AppState.isFixtureMode {
                switch category {
                case .artists:
                    items = appState.demoMusicArtists()
                case .albums(let artistID):
                    items = appState.demoMusicAlbums(artistID: artistID)
                case .songs(let albumID):
                    items = appState.demoMusicSongs(albumID: albumID)
                }
            } else {
                guard let client = appState.client else {
                    throw JellyfinClientError.unauthorized
                }
                switch category {
                case .artists:
                    items = try await client.musicArtists()
                case .albums(let artistID):
                    items = try await client.musicAlbums(artistID: artistID)
                case .songs(let albumID):
                    items = try await client.musicSongs(albumID: albumID)
                }
            }
            errorMessage = nil
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
        }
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
            .cinewispNavigationDestination()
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

/// Shown when the account has no libraries, instead of an endless loading spinner.
struct EmptyLibraryView: View {
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Nothing to watch yet", systemImage: "film.stack")
        } description: {
            Text("There aren't any movies, shows, or music here yet. Ask the person who set up your library to add some, then try again.")
        } actions: {
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("empty-library-retry")
        }
    }
}

/// A small, non-blocking note for when part of Home couldn't load.
struct HomeNoticeView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Some rows couldn't load")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            Button("Try Again", action: retry)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("home-notice-retry")
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-notice")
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
