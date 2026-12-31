@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

struct ServerDiscoveryTests {
    /// Each test has its own.
    private let server = StubServer()

    @Test
    func findsTheAddressWhereTheSameServerAnswers() async throws {
        let home = try #require(URL(string: "http://192.0.2.1:8096"))
        let away = try #require(URL(string: "https://away.example"))
        let other = try #require(URL(string: "https://other.example"))
        server.reply = { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            switch request.url?.host() {
            case "away.example":
                return StubServer.Reply(json: #"{"Id":"server-id","ServerName":"Home"}"#)
            case "other.example":
                return StubServer.Reply(json: #"{"Id":"someone-else","ServerName":"Other"}"#)
            default:
                throw URLError(.timedOut)
            }
        }

        let nearby = DiscoveredServer(id: "server-id", name: "Home", address: home, version: nil)
        let locator = ServerLocator(urlSession: server.urlSession, nearby: { [nearby] })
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
        server.reply = { request in
            let id = request.url?.host == "a.example" ? "a" : "b"
            return StubServer.Reply(json: #"{"Id":"\#(id)","ServerName":"Server \#(id.uppercased())","Version":"10.10.0"}"#)
        }

        let discovery = ServerDiscovery(
            transport: transport,
            urlSession: server.urlSession,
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
        server.reply = { request in
            guard let url = request.url, [url.host, url.port.map(String.init)].compactMap({ $0 }).joined(separator: ":") == working else {
                throw URLError(.timedOut)
            }
            return StubServer.Reply(json: #"{"Id":"home","ServerName":"Home","Version":"10.11.0"}"#)
        }
        let reply = Data(#"{"Address":"\#(named)","Id":"home","Name":"Home"}"#.utf8)
        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(responses: [reply, reply], sender: "192.168.1.50"),
            urlSession: server.urlSession,
            localCandidates: { [] }
        )
        #expect(try await discovery.discover(timeout: 0.1).map(\.address.absoluteString) == [expected])
    }

    @Test
    func theNamedAddressComesFirstWhenEveryAddressWorks() async throws {
        server.reply = { _ in
            StubServer.Reply(json: #"{"Id":"home","ServerName":"Home","Version":"10.11.0"}"#)
        }
        let named = ["https://movies.example", "http://192.168.1.60:9000"].map {
            Data(#"{"Address":"\#($0)","Id":"home","Name":"Home"}"#.utf8)
        }
        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(responses: named + named, sender: "192.168.1.50"),
            urlSession: server.urlSession,
            localCandidates: { [] }
        )
        #expect(try await discovery.discover(timeout: 0.1).map(\.address.absoluteString) == ["https://movies.example"])
        #expect([3, 1, 3, 2, 1].uniqued() == [3, 1, 2])
    }

    @Test
    func anotherServerAtTheNamedAddressIsNotMistakenForTheOneThatReplied() async throws {
        server.reply = { request in
            let id = request.url?.host == "192.168.1.50" ? "home" : "neighbor"
            return StubServer.Reply(json: #"{"Id":"\#(id)","ServerName":"\#(id)","Version":"10.11.0"}"#)
        }
        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(
                responses: [Data(#"{"Address":"http://172.17.0.2:8096","Id":"home","Name":"Home"}"#.utf8)],
                sender: "192.168.1.50"
            ),
            urlSession: server.urlSession,
            localCandidates: { [] }
        )
        #expect(try await discovery.discover(timeout: 0.1).map(\.id) == ["home"])
    }

    @Test
    func fallsBackToBoundedLocalHTTPDiscovery() async throws {
        server.reply = { request in
            guard request.url?.host == "10.175.7.34" else {
                throw URLError(.cannotConnectToHost)
            }
            return StubServer.Reply(json: #"{"Id":"local-server","ServerName":"Local Jellyfin","Version":"10.10.0"}"#)
        }

        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(responses: []),
            urlSession: server.urlSession,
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
        server.reply = { _ in
            StubServer.Reply(json: #"{"Id":"local-server","ServerName":"Local Jellyfin","Version":"10.10.0"}"#)
        }

        let discovery = ServerDiscovery(
            transport: ServerDiscoveryTransportStub(
                shouldFail: true
            ),
            urlSession: server.urlSession,
            localCandidates: {
                guard let address = URL(string: "http://10.175.7.34:8096") else {
                    return []
                }
                return [address]
            }
        )

        #expect(try await discovery.discover(timeout: 0.1).map(\.id) == ["local-server"])
    }

    @Test
    func theFirstAddressThatAnswersWinsAndTheMostHelpfulProblemIsReported() async throws {
        server.reply = { request in
            switch request.url?.host() {
            case "works.example": StubServer.Reply(json: #"{"Id":"server","ServerName":"Home","Version":"12.4.0"}"#)
            case "new.example": StubServer.Reply(json: #"{"StartupWizardCompleted":false}"#)
            case "open.example": throw URLError(.appTransportSecurityRequiresSecureConnection)
            case "expired.example": throw URLError(.serverCertificateHasBadDate)
            case "homemade.example": throw URLError(.serverCertificateUntrusted)
            default: throw URLError(.cannotConnectToHost)
            }
        }
        let locator = ServerLocator(urlSession: server.urlSession, nearby: { [] })
        func identify(_ hosts: String...) async throws -> URL {
            try await locator.identify(anyOf: hosts.compactMap { URL(string: "https://\($0)") }).address
        }
        #expect(try await identify("off.example", "works.example").host() == "works.example")
        await #expect(throws: JellyfinClientError.startupWizardIncomplete) { try await identify("off.example", "new.example", "open.example") }
        await #expect(throws: JellyfinClientError.insecureAddress) { try await identify("off.example", "open.example", "off.example") }
        for host in ["expired.example", "homemade.example"] {
            await #expect(throws: JellyfinClientError.untrustedCertificate) { try await identify("open.example", "off.example", host) }
        }
        #expect(UserFacingError.message(for: JellyfinClientError.untrustedCertificate).contains("certificate"))
        await #expect(throws: JellyfinClientError.invalidServerURL) { try await identify() }

        let address = try #require(URL(string: "https://works.example"))
        #expect(await locator.isAnotherServer(at: address, serverID: "other"))
        #expect(await !locator.isAnotherServer(at: address, serverID: "server"))
        let missing = try #require(URL(string: "https://off.example"))
        #expect(await !locator.isAnotherServer(at: missing, serverID: "server"))
    }

    @Test
    func onlyVersionsThatAnswerEveryQuestionWork() throws {
        let address = try #require(URL(string: "http://home.local"))
        func isTooOld(_ version: String?) -> Bool {
            DiscoveredServer(id: "server", name: "Home", address: address, version: version).isTooOld
        }
        #expect(isTooOld("10.8.13"))
        #expect(!isTooOld("10.9.0"))
        #expect(!isTooOld("10.11.2"))
        #expect(!isTooOld("12.4.0"))
        #expect(!isTooOld(nil))
        #expect(UserFacingError.message(for: JellyfinClientError.serverTooOld).contains("older version"))
        #expect(UserFacingError.message(for: JellyfinClientError.insecureAddress).contains("https"))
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
