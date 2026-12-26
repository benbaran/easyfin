import Foundation

/// Finds which of a server's addresses answers right now, such as one at home and another away from home.
public struct ServerLocator: Sendable {
    private let urlSession: URLSession?
    private let nearby: @Sendable () async throws -> [DiscoveredServer]

    public init(
        urlSession: URLSession? = nil,
        nearby: @escaping @Sendable () async throws -> [DiscoveredServer] = { try await ServerDiscovery().discover() }
    ) {
        self.urlSession = urlSession
        self.nearby = nearby
    }

    /// Whether the app may switch to an address nobody typed. It never gives up encryption by itself,
    /// because someone on an untrusted network could then read the sign-in.
    public static func canSwitch(from current: URL, to other: URL) -> Bool {
        current.scheme?.lowercased() != "https" || other.scheme?.lowercased() == "https"
    }

    /// Asks every address at once and returns the first where the expected server answers.
    /// The question doesn't include the sign-in, so a different server at that address never sees it.
    public func firstReachable(_ addresses: [URL], serverID: String) async -> URL? {
        await withTaskGroup(of: URL?.self) { group in
            for address in addresses {
                group.addTask {
                    let server = try? await JellyfinClient.validateServer(at: address, timeout: 8, urlSession: urlSession)
                    return server?.id == serverID ? address : nil
                }
            }
            for await address in group {
                if let address {
                    group.cancelAll()
                    return address
                }
            }
            return nil
        }
    }

    /// Asks every address at once, but returns the earliest in the list where the server answers.
    public func preferredReachable(_ addresses: [URL], serverID: String) async -> URL? {
        let checks = addresses.map { address in
            Task { await firstReachable([address], serverID: serverID) }
        }
        defer { checks.forEach { $0.cancel() } }
        for check in checks {
            if let address = await check.value {
                return address
            }
        }
        return nil
    }

    public func identify(_ address: URL) async throws -> DiscoveredServer {
        try await JellyfinClient.validateServer(at: address, timeout: 8, urlSession: urlSession)
    }

    /// Looks for the same server on this network, in case its address changed.
    public func findNearby(serverID: String) async -> DiscoveredServer? {
        let servers = try? await nearby()
        return servers?.first { $0.id == serverID }
    }
}
