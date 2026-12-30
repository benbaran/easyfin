import CinewispCore
import Foundation
import Observation

/// The signed-in profile's playlists.
@MainActor
@Observable
final class PlaylistsModel {
    private(set) var all: [JellyfinItem] = []

    private let account: AccountModel
    private var loadGeneration = RequestGeneration()

    init(account: AccountModel) {
        self.account = account
    }

    func load() async throws {
        guard let client = account.client else { return }
        let generation = loadGeneration.begin()
        let playlists = try await client.playlists()
        guard loadGeneration.isCurrent(generation) else { return }
        all = playlists
    }

    func clear() {
        _ = loadGeneration.begin()
        all = []
    }

    func items(in playlist: JellyfinItem) async throws -> [JellyfinItem] {
        guard let client = account.client else { return [] }
        return try await client.playlistItems(playlist.id)
    }

    func create(named name: String) async throws {
        guard let client = account.client else { return }
        let playlistID = try await client.createPlaylist(name: name)
        all.append(try await client.item(id: playlistID))
        all.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func rename(_ playlist: JellyfinItem, named name: String) async throws {
        let renamed = playlist.copy(name: name)
        guard let client = account.client else { return }
        try await client.renamePlaylist(playlist.id, name: name)
        guard let index = all.firstIndex(of: playlist) else { return }
        all[index] = renamed
    }

    func delete(_ playlist: JellyfinItem) async throws {
        guard let client = account.client else { return }
        try await client.deletePlaylist(playlist.id)
        all.removeAll { $0.id == playlist.id }
    }

    func add(_ item: JellyfinItem, to playlist: JellyfinItem) async throws {
        guard let client = account.client else { return }
        try await client.add([item.id], toPlaylist: playlist.id)
    }

    func remove(_ entry: JellyfinItem, from playlist: JellyfinItem) async throws {
        guard let client = account.client else { return }
        try await client.remove(
            [entry.playlistItemID ?? entry.id],
            fromPlaylist: playlist.id
        )
    }

    func move(
        _ entry: JellyfinItem,
        in playlist: JellyfinItem,
        to index: Int
    ) async throws {
        guard let client = account.client else { return }
        try await client.movePlaylistEntry(
            entry.playlistItemID ?? entry.id,
            in: playlist.id,
            to: index
        )
    }
}
