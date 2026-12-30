import CinewispCore
import Foundation
import Observation

/// Remembers media servers and looks for new ones nearby.
@MainActor
@Observable
final class ServerFinder {
    enum SearchResult: Equatable {
        case found
        case problem(String)
        /// The search was cancelled, or another one is already running.
        case stopped
    }

    private(set) var saved: [SavedServer] = []
    private(set) var discovered: [DiscoveredServer] = []
    private(set) var isSearching = false
    /// The only server found by an automatic search, offered as the one to use.
    private(set) var suggestion: DiscoveredServer?

    private let store: SavedServerStore
    private let discovery = ServerDiscovery()
    private let locator: ServerLocator

    init(defaults: UserDefaults, locator: ServerLocator = ServerLocator()) {
        self.locator = locator
        store = SavedServerStore(defaults: AppState.samples?.savedServerDefaults ?? defaults)
        if let samples = AppState.samples {
            discovered = [samples.server]
        }
        saved = store.load()
    }

    @discardableResult
    func search(automatic: Bool = false) async -> SearchResult {
        guard !isSearching else { return .stopped }
        isSearching = true
        suggestion = nil
        defer { isSearching = false }

        discovered = merge(await reachableSavedServers(), into: [])

        let result: SearchResult
        do {
            try Task.checkCancellation()
            let localServers = try await searchLocalNetwork()
            try Task.checkCancellation()
            for server in localServers {
                store.rememberDiscovered(server)
            }
            saved = store.load()
            discovered = merge(localServers, into: discovered)
            result = discovered.isEmpty
                ? .problem("No media server answered. Confirm the server and this device are on the same Wi-Fi. " +
                    "You can still enter the server address manually.")
                : .found
        } catch is CancellationError {
            return .stopped
        } catch {
            result = discovered.isEmpty
                ? .problem("Automatic discovery isn't available here. \(UserFacingError.message(for: error)) " +
                    "Enter the server address manually to continue.")
                : .found
        }
        if automatic, discovered.count == 1 {
            suggestion = discovered.first
        }
        return result
    }

    func resolve(_ value: String) async throws -> DiscoveredServer {
        if let samples = AppState.samples {
            return try samples.resolveServer()
        }
        let candidates = JellyfinURL.serverCandidates(from: value)
        guard !candidates.isEmpty else {
            throw JellyfinClientError.invalidServerURL
        }
        let server = try await locator.identify(anyOf: candidates)
        guard !server.isTooOld else { throw JellyfinClientError.serverTooOld }
        discovered = merge([server], into: discovered)
        return server
    }

    func remember(_ server: DiscoveredServer) {
        store.remember(server)
        saved = store.load()
    }

    /// What's known about the server someone signed in to.
    func server(for session: JellyfinSession) -> SavedServer? {
        guard let identifier = session.serverID else { return store.server(at: session.serverURL) }
        return store.server(withID: identifier)
    }

    /// Remembers where a server answers without counting it as a sign-in.
    func noticed(_ server: DiscoveredServer) {
        store.rememberDiscovered(server)
        saved = store.load()
    }

    func setAwayAddress(_ address: URL?, for server: SavedServer) {
        store.setAwayAddress(address, for: server.id)
        saved = store.load()
    }

    private func reachableSavedServers() async -> [DiscoveredServer] {
        if let samples = AppState.samples {
            return samples.reachableServers(from: saved)
        }
        return await withTaskGroup(of: DiscoveredServer?.self, returning: [DiscoveredServer].self) { group in
            var iterator = saved.makeIterator()
            func addNext() {
                guard !Task.isCancelled, let savedServer = iterator.next() else { return }
                group.addTask {
                    try? await JellyfinClient.validateServer(at: savedServer.address, timeout: 8)
                }
            }
            for _ in 0..<8 { addNext() }
            var candidates: [DiscoveredServer] = []
            for await server in group {
                if let server { candidates.append(server) }
                addNext()
            }
            return candidates
        }
    }

    private func searchLocalNetwork() async throws -> [DiscoveredServer] {
        if let samples = AppState.samples {
            return try await samples.discoverServers()
        }
        return try await discovery.discover()
    }

    private func merge(
        _ newServers: [DiscoveredServer],
        into existingServers: [DiscoveredServer]
    ) -> [DiscoveredServer] {
        var servers = Dictionary(uniqueKeysWithValues: existingServers.map { ($0.id, $0) })
        for server in newServers {
            servers[server.id] = server
        }
        return servers.values.sorted { lhs, rhs in
            let lhsIndex = saved.firstIndex(where: { $0.id == lhs.id })
            let rhsIndex = saved.firstIndex(where: { $0.id == rhs.id })
            if let lhsIndex, let rhsIndex {
                return lhsIndex < rhsIndex
            }
            if lhsIndex != nil { return true }
            if rhsIndex != nil { return false }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}
