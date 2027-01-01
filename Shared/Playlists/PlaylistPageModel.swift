import CinewispCore
import Observation

/// One playlist's page. The same title can be in it more than once, so its entries are told apart instead.
@MainActor
@Observable
final class PlaylistPageModel {
    private(set) var playlist: JellyfinItem
    private(set) var items: [JellyfinItem] = []
    private(set) var isLoading = true
    private(set) var errorMessage: String?
    private var isChanging = false

    init(playlist: JellyfinItem) {
        self.playlist = playlist
    }

    func load(appState: AppState) async {
        // Coming back to a list that's already there shouldn't replace it with a loading screen.
        isLoading = items.isEmpty
        defer { isLoading = false }
        let hasLoaded = await attempt(appState) {
            items = try await appState.playlists.items(in: playlist)
        }
        if !hasLoaded, items.isEmpty {
            items = await appState.playlists.savedItems(in: playlist)
        }
    }

    func rename(to name: String, appState: AppState) async throws {
        try await appState.playlists.rename(playlist, named: name)
        playlist = playlist.copy(name: name)
    }

    /// - Returns: Whether it worked.
    func delete(appState: AppState) async -> Bool {
        await attempt(appState) {
            try await appState.playlists.delete(playlist)
        }
    }

    func remove(_ entry: JellyfinItem, appState: AppState) async {
        await change(appState) {
            try await appState.playlists.remove(entry, from: playlist)
            items.removeAll { $0.entryID == entry.entryID }
        }
    }

    enum Direction: Int {
        case up = -1
        case down = 1
    }

    func canMove(_ entry: JellyfinItem, _ direction: Direction) -> Bool {
        destination(of: entry, direction) != nil
    }

    func move(_ entry: JellyfinItem, _ direction: Direction, appState: AppState) async {
        await change(appState) {
            guard let destination = destination(of: entry, direction) else { return }
            try await appState.playlists.move(entry, in: playlist, to: destination)
            // The list may have been loaded again meanwhile.
            guard let position = position(of: entry), items.indices.contains(destination) else { return }
            items.insert(items.remove(at: position), at: destination)
        }
    }

    private func position(of entry: JellyfinItem) -> Int? {
        items.firstIndex { $0.entryID == entry.entryID }
    }

    private func destination(of entry: JellyfinItem, _ direction: Direction) -> Int? {
        position(of: entry).map { $0 + direction.rawValue }.flatMap { items.indices.contains($0) ? $0 : nil }
    }

    /// One change at a time, because each counts on where the one before left everything.
    private func change(_ appState: AppState, _ action: () async throws -> Void) async {
        guard !isChanging else { return }
        isChanging = true
        defer { isChanging = false }
        await attempt(appState, action)
    }

    @discardableResult
    private func attempt(_ appState: AppState, _ action: () async throws -> Void) async -> Bool {
        do {
            try await action()
            errorMessage = nil
            return true
        } catch {
            if let message = appState.handleFailure(error) {
                errorMessage = message
            }
            return false
        }
    }
}

extension JellyfinItem {
    /// A title's place in a playlist, which stays different when the title is there twice.
    var entryID: String { playlistItemID ?? id }
}
