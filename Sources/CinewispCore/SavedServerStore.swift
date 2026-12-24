import Foundation

public final class SavedServerStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "easyfin.savedServers"
    private let firstDiscoveryKey = "easyfin.initialDiscoveryAttempted.v2"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [SavedServer] {
        guard let data = defaults.data(forKey: key),
              let servers = try? JSONDecoder().decode([SavedServer].self, from: data) else {
            return []
        }
        return servers.sorted { $0.lastConnected > $1.lastConnected }
    }

    public func remember(_ server: DiscoveredServer) {
        save(server, connected: true)
    }

    public func rememberDiscovered(_ server: DiscoveredServer) {
        save(server, connected: false)
    }

    private func save(_ server: DiscoveredServer, connected: Bool) {
        var servers = load()
        let previous = servers.first { $0.id == server.id || $0.address == server.address }
        let saved = SavedServer(
            id: server.id,
            name: server.name,
            address: server.address,
            lastConnected: connected ? .now : (previous?.lastConnected ?? .distantPast)
        )
        servers.removeAll { $0.id == saved.id || $0.address == saved.address }
        servers.insert(saved, at: 0)
        save(servers)
    }

    public func forget(_ server: SavedServer) {
        save(load().filter { $0.id != server.id })
    }

    public func shouldAttemptInitialDiscovery() -> Bool {
        !defaults.bool(forKey: firstDiscoveryKey)
    }

    public func markInitialDiscoveryAttempted() {
        defaults.set(true, forKey: firstDiscoveryKey)
    }

    private func save(_ servers: [SavedServer]) {
        guard let data = try? JSONEncoder().encode(servers) else { return }
        defaults.set(data, forKey: key)
    }
}
