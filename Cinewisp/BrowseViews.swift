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

enum MusicCategory {
    case artists
    case albums(artistID: String?)
    case songs(albumID: String?)
}

/// The newest look at someone's music: its albums and artists, with everything one step further.
struct MusicHomeView: View {
    /// Enough to choose from without waiting for a whole collection.
    private static let previewCount = 20

    @Environment(AppState.self) private var appState
    @State private var albums = ItemPager(startsLoading: true)
    @State private var artists = ItemPager(startsLoading: true)

    var body: some View {
        Group {
            if !albums.items.isEmpty || !artists.items.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                        row("Albums", page: .albums, pager: albums)
                        row("Artists", page: .artists, pager: artists)
                        NavigationLink(value: CinewispPage.songs) {
                            Label("All Songs", systemImage: "music.note.list")
                                .actionLabel()
                        }
                        .quietButton()
                        .padding(.horizontal, Style.margin)
                        .accessibilityIdentifier("music-songs")
                    }
                    .padding(.top, Style.topSpacing)
                    .padding(.bottom)
                }
                .screenTitle("Music")
            } else if albums.isLoading || artists.isLoading {
                LoadingStateView("Loading music…")
                    .screenTitle("Music")
            } else if let message = albums.errorMessage ?? artists.errorMessage {
                PrimaryErrorView(title: "Couldn't load your music", message: message) {
                    Task { await load() }
                }
                .screenTitle("Music")
            } else {
                // Songs without an album or an artist still play, and without any songs, this says so.
                MusicListView(title: "Music", category: .songs(albumID: nil))
            }
        }
        .task { await load() }
        .updates(albums, from: appState.actions)
        .updates(artists, from: appState.actions)
    }

    @ViewBuilder
    private func row(_ title: String, page: CinewispPage, pager: ItemPager) -> some View {
        let items = Array(pager.items.prefix(Self.previewCount))
        if !items.isEmpty {
            CardRow(items: items) {
                SectionLink(title: title, value: page)
                    .accessibilityIdentifier("music-\(title.lowercased())")
            } cards: {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        MediaCard(item: item, client: appState.client)
                    }
                    .cardButton(isRound: item.type == "MusicArtist")
                    .itemMenu(item)
                    .accessibilityIdentifier("music-home-\(item.id)")
                }
            }
        }
    }

    private func load() async {
        async let albumLoad: Void = albums.load(.albums(artistID: nil), appState: appState)
        async let artistLoad: Void = artists.load(.artists, appState: appState)
        _ = await (albumLoad, artistLoad)
    }
}

private extension ItemPager {
    func load(_ category: MusicCategory, appState: AppState) async {
        // Songs show small covers, which are quick to load.
        var cards: MediaCard.Shape? = .poster
        if case .songs = category { cards = nil }
        await load(appState: appState, cards: cards) { startIndex, limit in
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
                MessageView(
                    "No music here yet",
                    systemImage: "music.note",
                    message: "Add music to your library and try again."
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
        PageList {
            if isAlbum, let song = pager.items.first {
                albumHeading(song)
            }
            ListActions(actions: listActions)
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

    private var listActions: [ListAction] {
        var actions = [ListAction("Play All", systemImage: "play.fill", identifier: "music-play-all") {
            if let first = pager.items.first {
                play(first)
            }
        }]
        if pager.items.count > 1 {
            actions.append(ListAction("Shuffle", systemImage: "shuffle", identifier: "music-shuffle-all") {
                Task { await shuffleAll() }
            })
        }
        return actions
    }

    private var isAlbum: Bool {
        if case .songs(.some) = category { return true }
        return false
    }

    /// The cover once and large, instead of small beside every song.
    private func albumHeading(_ song: JellyfinItem) -> some View {
        Section {
            VStack(spacing: Style.spacing) {
                AuthenticatedArtworkImage(client: appState.client, item: song, maxWidth: Style.posterPictureWidth)
                    .frame(width: Style.albumCoverSize, height: Style.albumCoverSize)
                    .background(Style.artworkBackground)
                    .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
                    .accessibilityHidden(true)
                let details = [albumArtist, song.productionYear.map(String.init)].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
#if os(tvOS)
            .padding(.bottom, Style.groupSpacing)
#endif
        }
    }

    /// Whoever made every song in the list, or nobody when they differ.
    private var albumArtist: String? {
        let artists = Set(pager.items.map { ($0.artists ?? []).joined(separator: ", ") })
        return artists.count == 1 ? artists.first.flatMap { $0.isEmpty ? nil : $0 } : nil
    }

    /// Artists and albums are easier to recognize by their pictures.
    private var covers: some View {
        ScrollView {
            CardColumns {
                ForEach(pager.items) { item in
                    NavigationLink(value: item) {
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

    private func songCover(_ item: JellyfinItem) -> some View {
        AuthenticatedArtworkImage(client: appState.client, item: item, maxWidth: 200)
            .frame(width: Style.thumbnailSize, height: Style.thumbnailSize)
            .background(Style.artworkBackground)
            .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
            .accessibilityHidden(true)
    }

    private func songLabel(_ item: JellyfinItem) -> some View {
        HStack(spacing: Style.rowSpacing) {
            if isAlbum {
                Text(item.indexNumber.map(String.init) ?? "")
                    .monospacedDigit()
                    .foregroundStyle(Style.detail)
#if os(iOS)
                    .frame(minWidth: Style.numberWidth, minHeight: Style.buttonHeight, alignment: .leading)
#else
                    // Below the symbols of the buttons.
                    .frame(width: Style.thumbnailSize)
#endif
            } else {
                songCover(item)
            }
            VStack(alignment: .leading) {
                Text(item.name)
                    .foregroundStyle(Color.primary)
                if !isAlbum || albumArtist == nil, let artists = item.artists, !artists.isEmpty {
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
        await pager.load(category, appState: appState)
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
        MessageView(
            "Nothing to watch yet",
            systemImage: "film.stack",
            message: "There aren't any movies, shows, or music here yet. Ask the person who set up your library to add some, then try again."
        ) {
            Button(action: retry) {
                Text("Try Again").actionLabel()
            }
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
        MessageView(title, systemImage: "exclamationmark.triangle", message: message) {
            Button(action: retry) {
                Text("Try Again").actionLabel()
            }
            .prominentButton()
#if os(iOS)
            // The library can't be reached, but these are here.
            if !appState.downloads.finished.isEmpty {
                Button {
                    isShowingDownloads = true
                } label: {
                    Text("Watch Downloads").actionLabel()
                }
                .quietButton()
                .accessibilityIdentifier("watch-downloads")
            }
#endif
        }
#if os(iOS)
        .navigationDestination(isPresented: $isShowingDownloads) { DownloadsView() }
#endif
    }
}
