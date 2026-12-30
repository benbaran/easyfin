import Foundation

public final class SavedServerStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "easyfin.savedServers"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [SavedServer] {
        guard let data = defaults.data(forKey: key),
              let servers = Diagnostics.attempt("Reading saved servers", in: .storage, {
                  try JSONDecoder().decode([SavedServer].self, from: data)
              }) else {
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
        let previous = servers.first { $0.id == server.id }
        let saved = SavedServer(
            id: server.id,
            name: server.name,
            address: server.address,
            lastConnected: connected ? .now : (previous?.lastConnected ?? .distantPast),
            previousAddresses: previous.flatMap { earlierAddresses(of: $0, now: server.address) },
            awayAddress: previous?.awayAddress
        )
        // Another server can have the same address in another home, so only this one is replaced.
        servers.removeAll { $0.id == saved.id }
        servers.insert(saved, at: 0)
        save(servers)
    }

    public func server(withID id: String) -> SavedServer? {
        load().first { $0.id == id }
    }

    /// The server someone signed in to at an address, even if it answers somewhere else now.
    public func server(at address: URL) -> SavedServer? {
        let servers = load()
        return servers.first { $0.address == address } ?? servers.first { $0.addresses.contains(address) }
    }

    public func setAwayAddress(_ address: URL?, for serverID: String) {
        save(load().map { server in
            var server = server
            if server.id == serverID {
                server.awayAddress = address
            }
            return server
        })
    }

    private func earlierAddresses(of server: SavedServer, now address: URL) -> [URL]? {
        let earlier = ([server.address] + (server.previousAddresses ?? [])).filter { $0 != address && $0 != server.awayAddress }
        return earlier.isEmpty ? nil : Array(earlier.prefix(4))
    }

    public func forget(_ server: SavedServer) {
        save(load().filter { $0.id != server.id })
    }

    private func save(_ servers: [SavedServer]) {
        guard let data = Diagnostics.attempt("Saving servers", in: .storage, {
            try JSONEncoder().encode(servers)
        }) else { return }
        defaults.set(data, forKey: key)
    }
}
