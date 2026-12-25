import Foundation

public protocol ServerDiscoveryTransport: Sendable {
    func responses(timeout: TimeInterval) async throws -> [Data]
}

public final class ServerDiscovery: @unchecked Sendable {
    private let transport: any ServerDiscoveryTransport
    private let urlSession: URLSession
    private let localCandidates: @Sendable () -> [URL]

    public init(
        transport: any ServerDiscoveryTransport = JellyfinUDPDiscoveryTransport(),
        urlSession: URLSession? = nil,
        localCandidates: @escaping @Sendable () -> [URL] = LocalNetworkCandidateProvider.serverURLs
    ) {
        self.transport = transport
        self.urlSession = urlSession ?? JellyfinClient.apiURLSession
        self.localCandidates = localCandidates
    }

    public func discover(timeout: TimeInterval = 3) async throws -> [DiscoveredServer] {
        var responses: [Data] = []
        do {
            responses = try await transport.responses(timeout: timeout)
        } catch {
            // Servers may still answer the wider search below.
            Diagnostics.record("Asking nearby servers to answer", in: .network, error: error)
        }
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
        if servers.isEmpty {
            servers = await discoverFromLocalHTTP()
        }
        return servers.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func discoverFromLocalHTTP() async -> [DiscoveredServer] {
        let candidates = localCandidates()
        guard !candidates.isEmpty else { return [] }

        var servers: [String: DiscoveredServer] = [:]
        var iterator = candidates.makeIterator()
        await withTaskGroup(of: DiscoveredServer?.self) { group in
            func addCandidate(_ candidate: URL?) {
                guard let candidate else { return }
                group.addTask {
                    try? await JellyfinClient.validateServer(
                        at: candidate,
                        urlSession: self.shortTimeoutSession()
                    )
                }
            }

            for _ in 0..<24 {
                addCandidate(iterator.next())
            }
            for await server in group {
                if let server {
                    servers[server.id] = server
                }
                addCandidate(iterator.next())
            }
        }
        return Array(servers.values)
    }

    private func shortTimeoutSession() -> URLSession {
        let configuration = urlSession.configuration
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 4
        return URLSession(configuration: configuration)
    }
}
