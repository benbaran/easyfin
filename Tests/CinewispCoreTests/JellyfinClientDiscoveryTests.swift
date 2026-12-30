@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test
    func findsTheAddressWhereTheSameServerAnswers() async throws {
        let home = try #require(URL(string: "http://192.0.2.1:8096"))
        let away = try #require(URL(string: "https://away.example"))
        let other = try #require(URL(string: "https://other.example"))
        URLProtocolStub.handler = { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            switch request.url?.host() {
            case "away.example":
                return response(to: request, json: #"{"Id":"server-id","ServerName":"Home"}"#)
            case "other.example":
                return response(to: request, json: #"{"Id":"someone-else","ServerName":"Other"}"#)
            default:
                throw URLError(.timedOut)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let nearby = DiscoveredServer(id: "server-id", name: "Home", address: home, version: nil)
        let locator = ServerLocator(urlSession: stubbedURLSession(), nearby: { [nearby] })
        #expect(await locator.firstReachable([home, other, away], serverID: "server-id") == away)
        #expect(await locator.firstReachable([home, other], serverID: "server-id") == nil)
        #expect(await locator.preferredReachable([other, away, home], serverID: "server-id") == away)
        #expect(await locator.preferredReachable([other], serverID: "server-id") == nil)
        #expect(try await locator.identify(away).name == "Home")
        #expect(await locator.findNearby(serverID: "server-id") == nearby)
        #expect(await locator.findNearby(serverID: "missing") == nil)

        #expect(ServerLocator.canSwitch(from: home, to: away))
        #expect(!ServerLocator.canSwitch(from: away, to: home))
    }

    @Test
    func discoversDeduplicatedReachableServers() async throws {
        let transport = ServerDiscoveryTransportStub(responses: [
            Data(#"{"Address":"https://b.example","Id":"b","Name":"B"}"#.utf8),
            Data(#"{"Address":"https://a.example","Id":"a","Name":"A"}"#.utf8),
            Data(#"{"Address":"https://a.example","Id":"a","Name":"Duplicate"}"#.utf8),
            Data(#"{"Address":"ftp://invalid.example","Id":"invalid","Name":"Invalid"}"#.utf8),
            Data("not-json".utf8)
        ])
        URLProtocolStub.handler = { request in
            let id = request.url?.host == "a.example" ? "a" : "b"
            return response(
                to: request,
                json: #"{"Id":"\#(id)","ServerName":"Server \#(id.uppercased())","Version":"10.10.0"}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        let discovery = ServerDiscovery(
            transport: transport,
            urlSession: stubbedURLSession(),
            localCandidates: { [] }
        )
        let servers = try await discovery.discover(timeout: 0.1)

        #expect(servers.map(\.id) == ["a", "b"])
        #expect(servers.first?.name == "Server A")
    }

    /// What the server names, which address works, and where the app should find it.
    @Test(arguments: [
        ("http://172.17.0.2:8096", "192.168.1.50:8096", "http://192.168.1.50:8096"),
        ("http://172.17.0.2:9000/jellyfin", "192.168.1.50:9000", "http://192.168.1.50:9000/jellyfin"),
        ("https://movies.example", "192.168.1.50:8096", "http://192.168.1.50:8096"),
        ("https://movies.example", "movies.example", "https://movies.example")
    ])
    func usesWhereAReplyCameFromWhenTheNamedAddressFails(named: String, working: String, expected: String) async throws {
        URLProtocolStub.handler = { request in
            guard let url = request.url, [url.host, url.port.map(String.init)].compactMap({ $0 }).joined(separator: ":") == working else {
                throw URLError(.timedOut)
            }
            return response(to: request, json: #"{"Id":"home","ServerName":"Home","Version":"10.11.0"}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let reply = Data(#"{"Address":"\#(named)","Id":"home","Name":"Home"}"#.utf8)
        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(responses: [reply, reply], sender: "192.168.1.50"),
            urlSession: stubbedURLSession(),
            localCandidates: { [] }
        )
        #expect(try await discovery.discover(timeout: 0.1).map(\.address.absoluteString) == [expected])
    }

    @Test
    func theNamedAddressComesFirstWhenEveryAddressWorks() async throws {
        URLProtocolStub.handler = { request in
            response(to: request, json: #"{"Id":"home","ServerName":"Home","Version":"10.11.0"}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let named = ["https://movies.example", "http://192.168.1.60:9000"].map {
            Data(#"{"Address":"\#($0)","Id":"home","Name":"Home"}"#.utf8)
        }
        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(responses: named + named, sender: "192.168.1.50"),
            urlSession: stubbedURLSession(),
            localCandidates: { [] }
        )
        #expect(try await discovery.discover(timeout: 0.1).map(\.address.absoluteString) == ["https://movies.example"])
        #expect([3, 1, 3, 2, 1].uniqued() == [3, 1, 2])
    }

    @Test
    func anotherServerAtTheNamedAddressIsNotMistakenForTheOneThatReplied() async throws {
        URLProtocolStub.handler = { request in
            let id = request.url?.host == "192.168.1.50" ? "home" : "neighbor"
            return response(to: request, json: #"{"Id":"\#(id)","ServerName":"\#(id)","Version":"10.11.0"}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(
                responses: [Data(#"{"Address":"http://172.17.0.2:8096","Id":"home","Name":"Home"}"#.utf8)],
                sender: "192.168.1.50"
            ),
            urlSession: stubbedURLSession(),
            localCandidates: { [] }
        )
        #expect(try await discovery.discover(timeout: 0.1).map(\.id) == ["home"])
    }

    @Test
    func fallsBackToBoundedLocalHTTPDiscovery() async throws {
        URLProtocolStub.handler = { request in
            guard request.url?.host == "10.175.7.34" else {
                throw URLError(.cannotConnectToHost)
            }
            return response(
                to: request,
                json: #"{"Id":"local-server","ServerName":"Local Jellyfin","Version":"10.10.0"}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(responses: []),
            urlSession: stubbedURLSession(),
            localCandidates: {
                guard let unreachable = URL(string: "http://10.175.7.33:8096"),
                      let reachable = URL(string: "http://10.175.7.34:8096") else {
                    return []
                }
                return [unreachable, reachable]
            }
        )
        let servers = try await discovery.discover(timeout: 0.1)

        #expect(servers.map(\.id) == ["local-server"])
        #expect(servers.first?.address == URL(string: "http://10.175.7.34:8096"))
    }

    @Test
    func fallsBackToHTTPWhenBroadcastPermissionIsUnavailable() async throws {
        URLProtocolStub.handler = { request in
            response(
                to: request,
                json: #"{"Id":"local-server","ServerName":"Local Jellyfin","Version":"10.10.0"}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(
                shouldFail: true
            ),
            urlSession: stubbedURLSession(),
            localCandidates: {
                guard let address = URL(string: "http://10.175.7.34:8096") else {
                    return []
                }
                return [address]
            }
        )

        #expect(try await discovery.discover(timeout: 0.1).map(\.id) == ["local-server"])
    }
}

private struct ServerDiscoveryTransportStub: ServerDiscoveryTransport {
    let responses: [ServerDiscoveryReply]
    let shouldFail: Bool

    init(responses: [Data] = [], sender: String? = nil, shouldFail: Bool = false) {
        self.responses = responses.map { ServerDiscoveryReply(data: $0, sender: sender) }
        self.shouldFail = shouldFail
    }

    func responses(timeout: TimeInterval) async throws -> [ServerDiscoveryReply] {
        if shouldFail {
            throw JellyfinClientError.transport("Broadcast unavailable")
        }
        return responses
    }
}
