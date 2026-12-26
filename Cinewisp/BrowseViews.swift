import SwiftUI

struct BrowseView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                            NavigationLink {
                                MusicHomeView()
                            } label: {
                                Label("Music", systemImage: "music.note")
                                    .actionLabel()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("browse-music")

                            LazyVGrid(columns: Style.libraryGrid(isLargeText: dynamicTypeSize.isAccessibilitySize), spacing: Style.sectionSpacing) {
                                ForEach(appState.home.libraries) { library in
                                    NavigationLink(value: library) {
                                        MediaCard(item: library, client: appState.client, shape: .library, fillsWidth: true)
                                    }
                                    .cardButton()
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
            .mainTitle("Browse")
            .cinewispNavigationDestination()
#if os(tvOS)
            .defaultFocus($focusedLibraryID, appState.home.libraries.first?.id)
#endif
            .task {
                if appState.home.libraries.isEmpty {
                    await appState.home.loadLibraries()
                }
            }
        }
    }
}

enum MusicCategory {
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
        .alignedRows()
        .screenTitle("Music")
    }
}

struct MusicListView: View {
    @Environment(AppState.self) private var appState
    let title: String
    let category: MusicCategory
    @State private var pager = ItemPager(startsLoading: true)
    @State private var isPreparingQueue = false

    var body: some View {
        Group {
            if pager.isLoading {
                LoadingStateView("Loading music…")
            } else if let errorMessage = pager.errorMessage {
                PrimaryErrorView(title: "Couldn't load your music", message: errorMessage) {
                    Task { await load() }
                }
            } else if pager.items.isEmpty {
                ContentUnavailableView(
                    "No music here yet",
                    systemImage: "music.note",
                    description: Text("Add music to your library and try again.")
                )
            } else {
                List {
                    if case .songs = category {
                        Button {
                            playAll()
                        } label: {
                            if isPreparingQueue {
                                ProgressView("Getting your songs ready…")
                            } else {
                                Label("Play All", systemImage: "play.fill")
                            }
                        }
                        .disabled(isPreparingQueue)
                        .accessibilityIdentifier("music-play-all")
                        if pager.items.count > 1 {
                            Button {
                                playAll(isShuffled: true)
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                            }
                            .disabled(isPreparingQueue)
                            .accessibilityIdentifier("music-shuffle-all")
                        }
                    }
                    ForEach(pager.items) { item in
                        musicRow(item)
                            .itemMenu(item)
                            .loadsMore(from: pager, after: item, appState: appState)
                    }
                    PageFooter(pager: pager)
                }
                .alignedRows()
            }
        }
        .updates(pager, from: appState.actions)
        .screenTitle(title)
        .task { await load() }
    }

    @ViewBuilder
    private func musicRow(_ item: JellyfinItem) -> some View {
        switch category {
        case .artists:
            NavigationLink {
                MusicListView(title: item.name, category: .albums(artistID: item.id))
            } label: {
                musicLabel(item)
            }
            .accessibilityIdentifier("music-artist-\(item.id)")
        case .albums:
            NavigationLink {
                MusicListView(title: item.name, category: .songs(albumID: item.id))
            } label: {
                musicLabel(item)
            }
            .accessibilityIdentifier("music-album-\(item.id)")
        case .songs:
            Button {
                play(item)
            } label: {
                musicLabel(item)
            }
            .accessibilityIdentifier("music-song-\(item.id)")
        }
    }

    private func musicLabel(_ item: JellyfinItem) -> some View {
        HStack(spacing: Style.spacing) {
            AuthenticatedArtworkImage(client: appState.client, item: item, maxWidth: 200)
                .frame(width: Style.thumbnailSize, height: Style.thumbnailSize)
                .background(Style.artworkBackground)
                .clipShape(artworkShape)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(item.name)
                    .foregroundStyle(Color.primary)
                if let artists = item.artists, !artists.isEmpty {
                    Text(artists.joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var artworkShape: AnyShape {
        if case .artists = category {
            return AnyShape(Circle())
        }
        return AnyShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
    }

    private func play(_ item: JellyfinItem) {
        prepareQueue { appState.play(item, queue: $0) }
    }

    private func playAll(isShuffled: Bool = false) {
        prepareQueue { songs in
            // A shuffle that always began with the same song wouldn't feel like one.
            guard let first = isShuffled ? songs.randomElement() : songs.first else { return }
            appState.play(first, queue: songs, isShuffled: isShuffled)
        }
    }

    /// Loads the rest of a long list first, so the queue includes every song.
    private func prepareQueue(_ start: @escaping @MainActor ([JellyfinItem]) -> Void) {
        guard !isPreparingQueue else { return }
        isPreparingQueue = true
        Task {
            await pager.loadAll(appState: appState)
            isPreparingQueue = false
            start(pager.items)
        }
    }

    private func load() async {
        await pager.load(appState: appState) { startIndex, limit in
            if let samples = AppState.samples {
                return samples.musicPage(category, startIndex: startIndex, limit: limit)
            }
            guard let client = appState.client else {
                throw JellyfinClientError.unauthorized
            }
            switch category {
            case .artists:
                return try await client.musicArtistPage(startIndex: startIndex, limit: limit)
            case .albums(let artistID):
                return try await client.musicAlbumPage(artistID: artistID, startIndex: startIndex, limit: limit)
            case .songs(let albumID):
                return try await client.musicSongPage(albumID: albumID, startIndex: startIndex, limit: limit)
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
                Section(titled: "Favorites and Collections") {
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
                                Label(playlist.name, systemImage: "music.note.list")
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
            .sheet(isPresented: $isCreatingPlaylist) {
                PlaylistNameView(title: "New Playlist", buttonTitle: "Create") { name in
                    try await appState.playlists.create(named: name)
                }
            }
            .task {
                if appState.playlists.all.isEmpty {
                    await appState.home.loadPlaylists()
                }
            }
        }
    }
}

struct LoadingStateView: View {
    let message: String
    @State private var isSlow = false

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        ProgressView {
            Text(isSlow ? "Still trying. Your library may be waking up…" : message)
                .foregroundStyle(Style.detail)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(8))
            isSlow = !Task.isCancelled
        }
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
                .prominentButton()
                .accessibilityIdentifier("empty-library-retry")
        }
    }
}

/// A small, non-blocking note for when part of Home couldn't load.
struct HomeNoticeView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Style.spacing) {
            Label {
                VStack(alignment: .leading, spacing: Style.tightSpacing) {
                    Text("Some rows couldn't load")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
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
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Style.cornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-notice")
    }
}

struct PrimaryErrorView: View {
    let title: String
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry)
                .prominentButton()
        }
    }
}
