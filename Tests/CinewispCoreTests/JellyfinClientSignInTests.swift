@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test
    func normalizesServerAddresses() {
        #expect(JellyfinURL.normalizedServerURL(from: " media.local:8096/ ") == URL(string: "http://media.local:8096"))
        #expect(JellyfinURL.normalizedServerURL(from: "https://jellyfin.example/base/") == URL(string: "https://jellyfin.example/base"))
        #expect(JellyfinURL.normalizedServerURL(from: "fe80::1") == URL(string: "http://[fe80::1]"))
        #expect(JellyfinURL.normalizedServerURL(from: "ftp://jellyfin.example") == nil)
        #expect(JellyfinURL.normalizedServerURL(from: "") == nil)
        #expect(JellyfinURL.normalizedServerURL(from: "://missing") == nil)
    }

    @Test
    func configuresAPIURLSessionPolicy() {
        let configuration = JellyfinClient.apiURLSessionConfiguration()

        #expect(configuration.timeoutIntervalForRequest == 30)
        #expect(configuration.timeoutIntervalForResource == 60)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpShouldSetCookies == false)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(configuration.urlCredentialStorage == nil)
    }

    @Test
    func suggestsStandardJellyfinPortsOnlyWhenPortAndPathAreOmitted() throws {
        let httpURLs = JellyfinURL.serverCandidates(from: "10.175.7.34")
        #expect(httpURLs.map(\.absoluteString) == [
            "http://10.175.7.34",
            "http://10.175.7.34:8096"
        ])

        let httpsURLs = JellyfinURL.serverCandidates(from: "https://jellyfin.example")
        #expect(httpsURLs.map(\.absoluteString) == [
            "https://jellyfin.example",
            "https://jellyfin.example:8920"
        ])

        // The system refuses unencrypted connections beyond the home, so the encrypted ones come first.
        func candidates(_ value: String) -> [String] { JellyfinURL.serverCandidates(from: value).map(\.absoluteString) }
        #expect(candidates("http://jellyfin.example:9000") == ["https://jellyfin.example:9000", "http://jellyfin.example:9000"])
        #expect(candidates("jellyfin.example") == ["https://jellyfin.example", "https://jellyfin.example:8920", "http://jellyfin.example"])
        #expect(candidates("8.8.8.8:8096") == ["https://8.8.8.8:8096", "http://8.8.8.8:8096"])
        #expect(candidates("nas.lan:8096") == ["https://nas.lan:8096", "http://nas.lan:8096"])
        #expect(candidates("nas.local") == ["http://nas.local", "http://nas.local:8096"])
        #expect(candidates("nas") == ["http://nas", "http://nas:8096"])
        #expect(JellyfinURL.serverCandidates(from: "https://jellyfin.example/base") == [
            try #require(URL(string: "https://jellyfin.example/base"))
        ])
        #expect(JellyfinURL.serverCandidates(from: "ftp://jellyfin.example").isEmpty)
    }

    @Test
    func signsInAndSendsClientIdentity() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/Users/AuthenticateByName")
            #expect(request.httpMethod == "POST")
            let authorization = request.value(forHTTPHeaderField: "Authorization")
            #expect(authorization?.hasPrefix("MediaBrowser ") == true)
            #expect(authorization?.contains("Client=\"Cinewisp\"") == true)
            #expect(authorization?.contains("Device=\"\(ClientIdentity.deviceName)\"") == true)
            #expect(authorization?.contains("Device=\"Apple\"") == false)
            #expect(authorization?.contains("Version=\"\(ClientIdentity.applicationVersion)\"") == true)
            #expect(authorization?.contains("Token=") == false)
            #expect(request.value(forHTTPHeaderField: "X-Emby-Authorization") == nil)
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let body = try #require(request.bodyData())
            let credentials = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
            #expect(credentials == ["Pw": "secret", "Username": "viewer"])
            return response(
                to: request,
                json: #"{"AccessToken":"token","User":{"Id":"user-id","Name":"Viewer"}}"#
            )
        }

        defer { URLProtocolStub.handler = nil }

        let session = try await JellyfinClient.signIn(
            serverURL: serverURL,
            username: "viewer",
            password: "secret",
            deviceID: "device-id",
            urlSession: stubbedURLSession()
        )

        #expect(session == JellyfinSession(
            serverURL: serverURL,
            accessToken: "token",
            userID: "user-id",
            username: "Viewer"
        ))
    }

    @Test
    func mapsRejectedCredentialsToActionableSignInError() async {
        URLProtocolStub.handler = { request in
            response(to: request, status: 400)
        }
        defer { URLProtocolStub.handler = nil }

        await #expect(throws: JellyfinClientError.unauthorized) {
            try await JellyfinClient.signIn(
                serverURL: serverURL,
                username: "viewer",
                password: "wrong",
                deviceID: "device-id",
                urlSession: stubbedURLSession()
            )
        }
    }

    @Test
    func validatesServerAndCompletesQuickConnect() async throws {
        URLProtocolStub.handler = { request in
            if request.url?.path != "/System/Info/Public" {
                #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("MediaBrowser ") == true)
                #expect(request.value(forHTTPHeaderField: "X-Emby-Authorization") == nil)
            }
            switch request.url?.path {
            case "/System/Info/Public":
                return response(
                    to: request,
                    json: #"{"Id":"server-id","ServerName":"Living Room","Version":"10.10.0","ProductName":"Jellyfin Server"}"#
                )
            case "/QuickConnect/Enabled":
                return response(to: request, json: "true")
            case "/QuickConnect/Initiate":
                #expect(request.httpMethod == "POST")
                return response(
                    to: request,
                    json: #"{"Authenticated":false,"Secret":"secret-value","Code":"123456"}"#
                )
            case "/QuickConnect/Connect":
                #expect(request.url?.query()?.contains("secret=secret-value") == true)
                return response(
                    to: request,
                    json: #"{"Authenticated":true,"Secret":"secret-value","Code":"123456"}"#
                )
            case "/Users/AuthenticateWithQuickConnect":
                let body = try #require(request.bodyData())
                let credentials = try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
                #expect(credentials == ["Secret": "secret-value"])
                return response(
                    to: request,
                    json: #"{"AccessToken":"token","User":{"Id":"user-id","Name":"Viewer"}}"#
                )
            default:
                Issue.record("Unexpected request: \(request.url?.absoluteString ?? "")")
                return response(to: request, status: 404)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let urlSession = stubbedURLSession()
        let server = try await JellyfinClient.validateServer(at: serverURL, urlSession: urlSession)
        #expect(server.id == "server-id")
        #expect(server.name == "Living Room")
        #expect(server.version == "10.10.0")

        #expect(try await JellyfinClient.isQuickConnectEnabled(
            at: serverURL,
            deviceID: "device-id",
            urlSession: urlSession
        ))
        let request = try await JellyfinClient.beginQuickConnect(
            at: serverURL,
            deviceID: "device-id",
            urlSession: urlSession
        )
        #expect(request == QuickConnectRequest(code: "123456", secret: "secret-value"))
        #expect(try await JellyfinClient.quickConnectIsAuthorized(
            at: serverURL,
            secret: request.secret,
            deviceID: "device-id",
            urlSession: urlSession
        ))
        let session = try await JellyfinClient.finishQuickConnect(
            at: serverURL,
            secret: request.secret,
            deviceID: "device-id",
            urlSession: urlSession
        )
        #expect(session.userID == "user-id")
        #expect(session.accessToken == "token")
    }

    @Test
    func anotherAddressChangesWhereRequestsGoButNotTheProfile() async throws {
        let away = try #require(URL(string: "https://away.example/media"))
        let moved = session().using(away)
        #expect(SavedProfile.identifier(for: moved) == SavedProfile.identifier(for: session()))
        #expect(moved.using(serverURL) == session())

        URLProtocolStub.handler = { request in
            #expect(request.url?.absoluteString.hasPrefix("https://away.example/media/Users/Me") == true)
            return response(to: request, status: 401)
        }
        defer { URLProtocolStub.handler = nil }
        await #expect(throws: JellyfinClientError.unauthorized) {
            try await JellyfinClient(session: moved, urlSession: stubbedURLSession()).checkSignIn()
        }
    }

    @Test
    func explainsWhenTheDeviceHasNoConnection() async {
        URLProtocolStub.handler = { _ in throw URLError(.notConnectedToInternet) }
        defer { URLProtocolStub.handler = nil }
        await #expect(throws: JellyfinClientError.notConnected) {
            try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).checkSignIn()
        }
        let explanation = UserFacingError.presentation(for: URLError(.notConnectedToInternet))
        #expect(explanation == UserFacingError.presentation(for: JellyfinClientError.notConnected))
        #expect(explanation.message.contains("Wi-Fi"))
        #expect(JellyfinClientError.notConnected.errorDescription != nil)
    }

    @Test
    func identifiesServerThatHasNotCompletedItsStartupWizard() async {
        URLProtocolStub.handler = { request in
            response(
                to: request,
                json: #"{"Id":"server-id","ServerName":"Living Room","StartupWizardCompleted":false}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        await #expect(throws: JellyfinClientError.startupWizardIncomplete) {
            try await JellyfinClient.validateServer(at: serverURL, urlSession: stubbedURLSession())
        }
    }

    @Test
    func mapsQuickConnectAndValidationFailures() async {
        URLProtocolStub.handler = { request in
            if request.url?.path == "/QuickConnect/Initiate" {
                return response(to: request, status: 401)
            }
            if request.url?.path == "/QuickConnect/Connect" {
                return response(to: request, status: 404)
            }
            return response(to: request, json: #"{"ServerName":"Incomplete"}"#)
        }
        defer { URLProtocolStub.handler = nil }

        let urlSession = stubbedURLSession()
        await #expect(throws: JellyfinClientError.invalidResponse) {
            try await JellyfinClient.validateServer(at: serverURL, urlSession: urlSession)
        }
        await #expect(throws: JellyfinClientError.quickConnectDisabled) {
            try await JellyfinClient.beginQuickConnect(
                at: serverURL,
                deviceID: "device-id",
                urlSession: urlSession
            )
        }
        await #expect(throws: JellyfinClientError.quickConnectExpired) {
            try await JellyfinClient.quickConnectIsAuthorized(
                at: serverURL,
                secret: "expired",
                deviceID: "device-id",
                urlSession: urlSession
            )
        }
    }

    /// Jellyfin doesn't check the current password of someone who manages the library unless the request names the account.
    @Test
    func changingAPasswordNamesTheAccountAndExplainsARefusal() async throws {
        let userID = session().userID
        URLProtocolStub.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/Users/Password")
            #expect(request.url?.query() == "userId=\(userID)")
            let body = try #require(request.bodyData().flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
            #expect(body["NewPw"] == "new")
            return response(to: request, status: body["CurrentPw"] == "old" ? 204 : 403, json: "")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        try await client.changePassword(from: "old", to: "new")
        await #expect(throws: ProfileChangeError.wrongPassword) {
            try await client.changePassword(from: "wrong", to: "new")
        }
    }

    @Test
    func aProfilesPictureIsSentTheWayServersReadIt() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/UserImage")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
            let picture = request.bodyData().flatMap { Data(base64Encoded: $0) }
            return response(to: request, status: picture == Data("picture".utf8) ? 204 : 403, json: "")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        try await client.setProfilePicture(Data("picture".utf8))
        await #expect(throws: ProfileChangeError.notAllowed) {
            try await client.setProfilePicture(Data("other".utf8))
        }
    }

    @Test
    func signingOutEndsTheServerSession() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/Sessions/Logout")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
            return response(to: request, status: 204)
        }
        defer { URLProtocolStub.handler = nil }

        try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).signOut()
    }

    @Test
    func signsInAnotherDeviceWithItsCode() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/QuickConnect/Authorize")
            let isKnown = request.url?.query() == "code=123456"
            return response(to: request, status: isKnown ? 200 : 404, json: "true")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        try await client.approveDevice(code: "123456")
        await #expect(throws: DeviceApprovalError.unknownCode) {
            try await client.approveDevice(code: "000000")
        }
    }
}
