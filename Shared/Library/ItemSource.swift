import CinewispCore

/// Which items a long list shows. The list's screen names one, and `ItemPager` asks for its pages.
enum ItemSource {
    case library(id: String?, filters: LibraryFilters)
    case person(id: String?, SearchGroup)
    case search(String, SearchGroup)
    case music(MusicCategory)

    func page(from client: JellyfinClient, startIndex: Int, limit: Int) async throws -> ItemsResponse {
        switch self {
        case .library(let id, let filters):
            try await client.itemPage(parentID: id, filters: filters, startIndex: startIndex, limit: limit)
        case .person(let id, let group):
            try await client.itemPage(personID: id, itemTypes: group.itemTypes, startIndex: startIndex, limit: limit)
        case .search(let term, let group):
            try await client.itemPage(searchTerm: term, itemTypes: group.itemTypes, startIndex: startIndex, limit: limit)
        case .music(.artists):
            try await client.musicArtistPage(startIndex: startIndex, limit: limit)
        case .music(.albums(let artistID)):
            try await client.musicAlbumPage(artistID: artistID, startIndex: startIndex, limit: limit)
        case .music(.songs(let albumID)):
            try await client.musicSongPage(albumID: albumID, startIndex: startIndex, limit: limit)
        }
    }
}

extension ItemSource {
    /// Searches aren't kept.
    fileprivate var isKept: Bool {
        if case .search = self { false } else { true }
    }
}

enum MusicCategory {
    case artists
    case albums(artistID: String?)
    case songs(albumID: String?)
}

extension ItemPager {
    func load(_ source: ItemSource, appState: AppState, reset: Bool = false, cards: MediaCard.Shape? = nil) async {
        let saved: PageLoader = { startIndex, limit in
            try await appState.account.ask { try await source.page(from: $0.recalling, startIndex: startIndex, limit: limit) }
        }
        await load(appState: appState, reset: reset, cards: cards, saved: source.isKept ? saved : nil) { startIndex, limit in
            try await appState.account.ask { try await source.page(from: $0, startIndex: startIndex, limit: limit) }
        }
    }

    /// The songs to shuffle, starting with any of them. A shuffle that always began with the same song, or one from the
    /// top of a long list, wouldn't feel like one.
    func songsToShuffle(from category: MusicCategory, appState: AppState) async -> [JellyfinItem] {
        var first = items.randomElement()
        if pages.hasMore, case .songs(let albumID) = category,
           let song = try? await appState.account.ask({
               try await $0.musicSongPage(albumID: albumID, limit: 1, isRandom: true).items.first
           }) {
            first = song
        }
        guard let first else { return [] }
        return [first] + items.filter { $0.id != first.id }
    }
}
