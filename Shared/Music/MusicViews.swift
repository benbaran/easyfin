import CinewispCore
import SwiftUI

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
        PageList(showsTitles: true) {
            if isAlbum, let song = pager.items.first {
                albumHeading(song)
            }
#if os(macOS)
            // An album's buttons are beside its cover.
            if !isAlbum {
                ListActions(actions: listActions)
            }
#else
            ListActions(actions: listActions)
#endif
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

#if os(macOS)
    /// The cover once and large, with everything about the album beside it.
    private func albumHeading(_ song: JellyfinItem) -> some View {
        HStack(alignment: .bottom, spacing: Style.margin) {
            albumCover(song)
            VStack(alignment: .leading, spacing: Style.tightSpacing) {
                Text(title)
                    .font(.title.bold())
                    .lineLimit(2)
                let details = albumDetails(song)
                if !details.isEmpty {
                    Text(details)
                        .foregroundStyle(Style.detail)
                }
                ListActions(actions: listActions)
            }
        }
        .padding(.vertical, Style.spacing)
    }
#else
    /// The cover once and large, instead of small beside every song.
    private func albumHeading(_ song: JellyfinItem) -> some View {
        Section {
            VStack(spacing: Style.spacing) {
                albumCover(song)
                let details = albumDetails(song)
                if !details.isEmpty {
                    Text(details)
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
#endif

    private func albumCover(_ song: JellyfinItem) -> some View {
        AuthenticatedArtworkImage(client: appState.client, item: song, maxWidth: Style.posterPictureWidth)
            .frame(width: Style.albumCoverSize, height: Style.albumCoverSize)
            .background(Style.artworkBackground)
            .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
            .accessibilityHidden(true)
    }

    private func albumDetails(_ song: JellyfinItem) -> String {
        [albumArtist, song.productionYear.map(String.init)].compactMap { $0 }.joined(separator: " · ")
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
