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
        do {
            let playlists = try await client.playlists()
            guard loadGeneration.isCurrent(generation) else { return }
            all = playlists
        } catch {
            let saved = await account.recall { try await $0.playlists() } ?? []
            if all.isEmpty, loadGeneration.isCurrent(generation) {
                all = saved
            }
            throw error
        }
    }

    func clear() {
        _ = loadGeneration.begin()
        all = []
    }

    func items(in playlist: JellyfinItem) async throws -> [JellyfinItem] {
        try await account.ask { try await $0.playlistItems(playlist.id) }
    }

    /// What was in it the last time, for while the library doesn't answer.
    func savedItems(in playlist: JellyfinItem) async -> [JellyfinItem] {
        await account.recall { try await $0.playlistItems(playlist.id) } ?? []
    }

    func create(named name: String) async throws {
        let created = try await account.ask { try await $0.item(id: try await $0.createPlaylist(name: name)) }
        all.append(created)
        all.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func rename(_ playlist: JellyfinItem, named name: String) async throws {
        try await account.ask { try await $0.renamePlaylist(playlist.id, name: name) }
        guard let index = all.firstIndex(of: playlist) else { return }
        all[index] = playlist.copy(name: name)
    }

    func delete(_ playlist: JellyfinItem) async throws {
        try await account.ask { try await $0.deletePlaylist(playlist.id) }
        all.removeAll { $0.id == playlist.id }
    }

    func add(_ item: JellyfinItem, to playlist: JellyfinItem) async throws {
        try await account.ask { try await $0.add([item.id], toPlaylist: playlist.id) }
    }

    func remove(_ entry: JellyfinItem, from playlist: JellyfinItem) async throws {
        try await account.ask { try await $0.remove([entry.entryID], fromPlaylist: playlist.id) }
    }

    func move(_ entry: JellyfinItem, in playlist: JellyfinItem, to index: Int) async throws {
        try await account.ask {
            try await $0.movePlaylistEntry(entry.entryID, in: playlist.id, to: index)
        }
    }
}
