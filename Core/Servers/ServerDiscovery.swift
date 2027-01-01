import Foundation

public struct ServerDiscoveryReply: Equatable, Sendable {
    public let data: Data
    /// The IP address the reply came from, which this device can reach.
    public let sender: String?

    public init(data: Data, sender: String? = nil) {
        self.data = data
        self.sender = sender
    }
}

public protocol ServerDiscoveryTransport: Sendable {
    func responses(timeout: TimeInterval) async throws -> [ServerDiscoveryReply]
}

public final class ServerDiscovery: Sendable {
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
        var responses: [ServerDiscoveryReply] = []
        do {
            responses = try await transport.responses(timeout: timeout)
        } catch {
            // Servers may still answer the wider search below.
            Diagnostics.record("Asking nearby servers to answer", in: .network, error: error)
        }
        let quickSession = shortTimeoutSession()
        defer { quickSession.finishTasksAndInvalidate() }
        var servers = await reachableServers(from: responses, using: quickSession)
        if servers.isEmpty {
            servers = await discoverFromLocalHTTP(using: quickSession)
        }
        return servers.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func reachableServers(from replies: [ServerDiscoveryReply], using session: URLSession) async -> [DiscoveredServer] {
        // A server answers more than once, and not always from the same address.
        var named: [String: [URL]] = [:]
        var guessed: [String: [URL]] = [:]
        for reply in replies {
            guard let info = try? JSONDecoder().decode(ServerDiscoveryInfo.self, from: reply.data),
                  !info.id.isEmpty,
                  let address = JellyfinURL.normalizedServerURL(from: info.address) else {
                continue
            }
            named[info.id, default: []].append(address)
            guessed[info.id, default: []] += Self.addresses(of: reply.sender, insteadOf: address)
        }
        let locator = ServerLocator(urlSession: session)
        return await withTaskGroup(of: DiscoveredServer?.self) { group in
            for (id, addresses) in named {
                let candidates = (addresses + guessed[id, default: []]).uniqued()
                group.addTask {
                    guard let address = await locator.preferredReachable(candidates, serverID: id) else { return nil }
                    return try? await locator.identify(address)
                }
            }
            return await group.reduce(into: []) { servers, server in
                if let server {
                    servers.append(server)
                }
            }
        }
    }

    /// A server in a container, or with several networks, often names an address that only works from the inside.
    /// Its reply still came from one that works.
    private static func addresses(of sender: String?, insteadOf address: URL) -> [URL] {
        guard let sender, var components = URLComponents(url: address, resolvingAgainstBaseURL: false) else { return [] }
        components.host = sender
        return [components.url, URL(string: "http://\(sender):8096")].compactMap { $0 }
    }

    private func discoverFromLocalHTTP(using session: URLSession) async -> [DiscoveredServer] {
        let candidates = localCandidates()
        guard !candidates.isEmpty else { return [] }

        var servers: [String: DiscoveredServer] = [:]
        var iterator = candidates.makeIterator()
        await withTaskGroup(of: DiscoveredServer?.self) { group in
            func addCandidate(_ candidate: URL?) {
                guard let candidate else { return }
                group.addTask {
                    try? await JellyfinClient.validateServer(at: candidate, urlSession: session)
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

    /// One for the whole search, which asks hundreds of addresses. Each session keeps memory until it's ended.
    private func shortTimeoutSession() -> URLSession {
        let configuration = urlSession.configuration
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 4
        return URLSession(configuration: configuration)
    }
}
