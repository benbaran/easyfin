@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@Suite(.serialized)
struct JellyfinClientTests {
    let serverURL: URL = {
        guard let url = URL(string: "https://jellyfin.example") else {
            fatalError("The test server URL must be valid.")
        }
        return url
    }()

    @Test
    func mapsHTTPDecodeAndTransportErrors() async {
        do {
            URLProtocolStub.handler = { request in
                response(to: request, status: 401)
            }
            let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
            await #expect(throws: JellyfinClientError.unauthorized) {
                try await client.libraries()
            }
        }
        defer { URLProtocolStub.handler = nil }

        URLProtocolStub.handler = { request in
            response(to: request, status: 503)
        }
        let requestFailureClient = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        await #expect(throws: JellyfinClientError.requestFailed(503)) {
            try await requestFailureClient.libraries()
        }

        URLProtocolStub.handler = { request in
            response(to: request, json: "not-json")
        }
        let decodeFailureClient = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        await #expect(throws: JellyfinClientError.decodingFailed) {
            try await decodeFailureClient.libraries()
        }

        URLProtocolStub.handler = { _ in
            throw URLError(.cannotConnectToHost)
        }
        let transportFailureClient = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        await #expect(throws: JellyfinClientError.self) {
            try await transportFailureClient.libraries()
        }
    }

    @Test
    func reportsCancelledRequestsAsCancellationInsteadOfNetworkFailure() async {
        defer { URLProtocolStub.handler = nil }
        URLProtocolStub.handler = { _ in
            throw URLError(.cancelled)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        await #expect(throws: CancellationError.self) {
            try await client.libraries()
        }
        await #expect(throws: CancellationError.self) {
            try await client.deletePlaylist("playlist-id")
        }
        await #expect(throws: CancellationError.self) {
            try await client.trickplayTile(itemID: "item", tileIndex: 0, width: 320, mediaSourceID: nil)
        }
    }

    @Test
    func describesClientErrors() {
        #expect(JellyfinClientError.invalidServerURL.errorDescription == "Enter a valid HTTP or HTTPS server URL.")
        #expect(JellyfinClientError.invalidResponse.errorDescription == "The server returned an invalid response.")
        #expect(JellyfinClientError.startupWizardIncomplete.errorDescription?.contains("first-time setup") == true)
        #expect(JellyfinClientError.unauthorized.errorDescription?.contains("Quick Connect") == true)
        #expect(JellyfinClientError.quickConnectDisabled.errorDescription == "Quick Connect is not enabled on this server.")
        #expect(JellyfinClientError.quickConnectExpired.errorDescription?.contains("expired") == true)
        #expect(JellyfinClientError.requestFailed(500).errorDescription == "The server returned an error (HTTP 500).")
        #expect(JellyfinClientError.decodingFailed.errorDescription == "The server response could not be read.")
        #expect(JellyfinClientError.transport("Offline").errorDescription == "Offline")
    }

    func session() -> JellyfinSession {
        JellyfinSession(
            serverURL: serverURL,
            accessToken: "secret token",
            userID: "user-id",
            username: "viewer"
        )
    }

    func playbackItem() -> JellyfinItem {
        JellyfinItem(
            id: "movie-id",
            name: "Movie",
            type: "Movie",
            overview: nil,
            productionYear: nil,
            runTimeTicks: nil,
            imageTags: nil,
            backdropImageTags: nil,
            userData: UserData(playbackPositionTicks: 123_456, played: false)
        )
    }

    func stubbedURLSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        return URLSession(configuration: configuration)
    }

    final class LockedValue<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var storedValue: Value

        init(_ value: Value) {
            storedValue = value
        }

        var value: Value {
            lock.withLock { storedValue }
        }

        func mutate(_ update: (inout Value) -> Void) {
            lock.withLock {
                update(&storedValue)
            }
        }
    }

    func response(
        to request: URLRequest,
        status: Int = 200,
        json: String = "{}"
    ) -> (HTTPURLResponse, Data) {
        guard let requestURL = request.url else {
            fatalError("The stubbed request must contain a URL.")
        }
        let response = HTTPURLResponse(
            url: requestURL,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )
        guard let response else {
            fatalError("The stubbed HTTP response must be valid.")
        }
        return (response, Data(json.utf8))
    }

    var itemsJSON: String {
        #"{"Items":[{"Id":"movie-id","Name":"Movie","Type":"Movie","RunTimeTicks":7200000000}],"TotalRecordCount":1}"#
    }
}
