@testable import CinewispCore
import Foundation
import Testing

struct ConnectionTests {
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

    @Test
    func aTitleWithoutANameDoesNotHideTheOthers() throws {
        let json = #"{"Items":[{"Id":"1","Name":null},{"Id":"2"},{"Id":"3","Name":"Film"}],"TotalRecordCount":3}"#
        let page = try JSONDecoder().decode(ItemsResponse.self, from: Data(json.utf8))
        #expect(page.items.map(\.name) == ["Untitled", "Untitled", "Film"])
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(JellyfinItem.self, from: Data(#"{"Name":"Film"}"#.utf8))
        }
    }
}

extension JellyfinClientTests {
    @Test
    func thePlusInANameReachesTheServer() async throws {
        URLProtocolStub.handler = { [self] request in
            #expect(request.url?.absoluteString.contains("studios=Disney%2B") == true)
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        _ = try await client.itemPage(filters: LibraryFilters(studio: "Disney+"), startIndex: 0)
    }

    @Test
    func asksWhereSomeoneStoppedAndForRandomSongs() async throws {
        URLProtocolStub.handler = { [self] request in
            if request.url?.path == "/UserItems/film/UserData" {
                return response(to: request, json: #"{"PlaybackPositionTicks":900}"#)
            }
            #expect(request.url?.absoluteString.contains("sortBy=Random") == true)
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.position(of: "film") == 900)
        _ = try await client.musicSongPage(limit: 1, isRandom: true)
    }

    @Test
    func theFirstAddressThatAnswersWinsAndTheMostHelpfulProblemIsReported() async throws {
        URLProtocolStub.handler = { [self] request in
            switch request.url?.host() {
            case "works.example": response(to: request, json: #"{"Id":"server","ServerName":"Home","Version":"12.4.0"}"#)
            case "new.example": response(to: request, json: #"{"StartupWizardCompleted":false}"#)
            case "open.example": throw URLError(.appTransportSecurityRequiresSecureConnection)
            case "expired.example": throw URLError(.serverCertificateHasBadDate)
            case "homemade.example": throw URLError(.serverCertificateUntrusted)
            default: throw URLError(.cannotConnectToHost)
            }
        }
        defer { URLProtocolStub.handler = nil }
        let locator = ServerLocator(urlSession: stubbedURLSession(), nearby: { [] })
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
}
