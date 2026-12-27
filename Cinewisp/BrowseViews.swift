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
                            CardColumns(width: Style.libraryWidth) {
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
                            }
#if os(tvOS)
                            .focusSection()
                            // Otherwise the remote enters at whichever library is closest.
                            .defaultFocus($focusedLibraryID, appState.home.libraries.first?.id, priority: .userInitiated)
#endif
                            genreChoices
                        }
                        .padding(.horizontal, Style.margin)
                        .padding(.vertical)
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
                        NavigationLink {
                            ItemListView(title: genre, initialFilters: LibraryFilters(genre: genre))
                        } label: {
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

enum MusicCategory {
    case artists
    case albums(artistID: String?)
    case songs(albumID: String?)
}

struct MusicHomeView: View {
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
            } else if case .songs = category {
                songs
            } else {
                covers
            }
        }
        .updates(pager, from: appState.actions)
        .screenTitle(title)
        .task { await load() }
    }

    private var songs: some View {
        List {
            Section {
                Button {
                    if let first = pager.items.first {
                        play(first)
                    }
                } label: {
                    Label("Play All", systemImage: "play.fill")
                }
                .accessibilityIdentifier("music-play-all")
                if pager.items.count > 1 {
                    Button {
                        Task { await shuffleAll() }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .accessibilityIdentifier("music-shuffle-all")
                }
            }
            Section {
                ForEach(pager.items) { item in
                    Button {
                        play(item)
                    } label: {
                        songLabel(item)
                    }
                    .accessibilityIdentifier("music-song-\(item.id)")
                    .itemMenu(item)
                    .loadsMore(from: pager, after: item, appState: appState)
                }
                PageFooter(pager: pager)
            }
        }
        .alignedRows()
    }

    /// Artists and albums are easier to recognize by their pictures.
    private var covers: some View {
        ScrollView {
            CardColumns {
                ForEach(pager.items) { item in
                    NavigationLink {
                        if case .artists = category {
                            MusicListView(title: item.name, category: .albums(artistID: item.id))
                        } else {
                            MusicListView(title: item.name, category: .songs(albumID: item.id))
                        }
                    } label: {
                        MediaCard(item: item, client: appState.client, fillsWidth: true)
                    }
                    .cardButton(isRound: isArtists)
                    .accessibilityIdentifier("\(isArtists ? "music-artist" : "music-album")-\(item.id)")
                    .itemMenu(item)
                    .loadsMore(from: pager, after: item, appState: appState)
                }
            }
            .padding(.horizontal, Style.margin)
            .padding(.top, Style.topSpacing)
            .padding(.bottom)
            PageFooter(pager: pager)
        }
    }

    private var isArtists: Bool {
        if case .artists = category { return true }
        return false
    }

    /// Songs show small covers, which are quick to load.
    private var cards: MediaCard.Shape? {
        if case .songs = category { return nil }
        return .poster
    }

    private func songLabel(_ item: JellyfinItem) -> some View {
        HStack(spacing: Style.rowSpacing) {
            AuthenticatedArtworkImage(client: appState.client, item: item, maxWidth: 200)
                .frame(width: Style.thumbnailSize, height: Style.thumbnailSize)
                .background(Style.artworkBackground)
                .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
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

    /// Starts right away. The rest of a long list joins the queue while the first song plays.
    private func play(_ item: JellyfinItem, queue: [JellyfinItem]? = nil, isShuffled: Bool = false) {
        appState.play(item, queue: queue ?? pager.items, isShuffled: isShuffled)
        guard let playback = appState.playback else { return }
        Task {
            await pager.eachRemainingPage { songs in
                guard appState.playback === playback else { return false }
                playback.addToQueue(songs.filter { $0.id != item.id })
                return true
            }
        }
    }

    /// A shuffle that always began with the same song, or one from the top of the list, wouldn't feel like one.
    private func shuffleAll() async {
        guard var first = pager.items.randomElement() else { return }
        var songs = pager.items
        if pager.pages.hasMore, case .songs(let albumID) = category,
           let song = try? await appState.client?.musicSongPage(albumID: albumID, limit: 1, isRandom: true).items.first {
            first = song
            if !songs.contains(where: { $0.id == song.id }) {
                songs.insert(song, at: 0)
            }
        }
        play(first, queue: songs, isShuffled: true)
    }

    private func load() async {
        await pager.load(appState: appState, cards: cards) { startIndex, limit in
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
                Section {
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
#if os(iOS)
                    NavigationLink {
                        DownloadsView()
                    } label: {
                        Label("Downloads", systemImage: "arrow.down.circle.fill")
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
            .newPlaylistPrompt(isPresented: $isCreatingPlaylist, playlists: appState.playlists)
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
        .centeredMessage()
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
                .quietButton()
                .accessibilityIdentifier("home-notice-retry")
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Style.cornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-notice")
    }
}

struct PrimaryErrorView: View {
#if os(iOS)
    @Environment(AppState.self) private var appState
    @State private var isShowingDownloads = false
#endif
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
#if os(iOS)
            // The library can't be reached, but these are here.
            if !appState.downloads.finished.isEmpty {
                Button("Watch Downloads") { isShowingDownloads = true }
                    .quietButton()
                    .accessibilityIdentifier("watch-downloads")
            }
#endif
        }
        .centeredMessage()
#if os(iOS)
        .navigationDestination(isPresented: $isShowingDownloads) { DownloadsView() }
#endif
    }
}
