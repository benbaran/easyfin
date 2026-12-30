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
        let playlists = if let samples = AppState.samples {
            samples.playlists
        } else {
            try await client.playlists()
        }
        guard loadGeneration.isCurrent(generation) else { return }
        all = playlists
    }

    func clear() {
        _ = loadGeneration.begin()
        all = []
    }

    func items(in playlist: JellyfinItem) async throws -> [JellyfinItem] {
        if let samples = AppState.samples {
            return samples.playlistItems(playlist)
        }
        guard let client = account.client else { return [] }
        return try await client.playlistItems(playlist.id)
    }

    func create(named name: String) async throws {
        if let samples = AppState.samples {
            all.append(samples.createPlaylist(named: name))
        } else {
            guard let client = account.client else { return }
            let playlistID = try await client.createPlaylist(name: name)
            all.append(try await client.item(id: playlistID))
        }
        all.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func rename(_ playlist: JellyfinItem, named name: String) async throws {
        let renamed = playlist.copy(name: name)
        if let samples = AppState.samples {
            samples.updatePlaylist(renamed)
        } else {
            guard let client = account.client else { return }
            try await client.renamePlaylist(playlist.id, name: name)
        }
        guard let index = all.firstIndex(of: playlist) else { return }
        all[index] = renamed
    }

    func delete(_ playlist: JellyfinItem) async throws {
        if let samples = AppState.samples {
            samples.deletePlaylist(playlist)
        } else {
            guard let client = account.client else { return }
            try await client.deletePlaylist(playlist.id)
        }
        all.removeAll { $0.id == playlist.id }
    }

    func add(_ item: JellyfinItem, to playlist: JellyfinItem) async throws {
        if let samples = AppState.samples {
            samples.add(item, to: playlist)
        } else {
            guard let client = account.client else { return }
            try await client.add([item.id], toPlaylist: playlist.id)
        }
    }

    func remove(_ entry: JellyfinItem, from playlist: JellyfinItem) async throws {
        if let samples = AppState.samples {
            samples.remove(entry, from: playlist)
        } else {
            guard let client = account.client else { return }
            try await client.remove(
                [entry.playlistItemID ?? entry.id],
                fromPlaylist: playlist.id
            )
        }
    }

    func move(
        _ entry: JellyfinItem,
        in playlist: JellyfinItem,
        to index: Int
    ) async throws {
        if let samples = AppState.samples {
            samples.move(entry, in: playlist, to: index)
        } else {
            guard let client = account.client else { return }
            try await client.movePlaylistEntry(
                entry.playlistItemID ?? entry.id,
                in: playlist.id,
                to: index
            )
        }
    }
}
