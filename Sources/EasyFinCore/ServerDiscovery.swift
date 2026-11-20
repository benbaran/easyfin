import Foundation

public protocol ServerDiscoveryTransport: Sendable {
    func responses(timeout: TimeInterval) async throws -> [Data]
}

public final class ServerDiscovery: @unchecked Sendable {
    private let transport: any ServerDiscoveryTransport
    private let urlSession: URLSession

    public init(
        transport: any ServerDiscoveryTransport = JellyfinUDPDiscoveryTransport(),
        urlSession: URLSession = .shared
    ) {
        self.transport = transport
        self.urlSession = urlSession
    }

    public func discover(timeout: TimeInterval = 3) async throws -> [DiscoveredServer] {
        let responses = try await transport.responses(timeout: timeout)
        var candidates: [String: ServerDiscoveryInfo] = [:]
        for data in responses {
            guard let candidate = try? JSONDecoder().decode(ServerDiscoveryInfo.self, from: data),
                  !candidate.id.isEmpty,
                  JellyfinURL.normalizedServerURL(from: candidate.address) != nil else {
                continue
            }
            candidates[candidate.id] = candidate
        }

        var servers: [DiscoveredServer] = []
        for candidate in candidates.values {
            guard let address = JellyfinURL.normalizedServerURL(from: candidate.address),
                  let server = try? await JellyfinClient.validateServer(at: address, urlSession: urlSession) else {
                continue
            }
            servers.append(server)
        }
        return servers.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
