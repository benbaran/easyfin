@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@Suite(.serialized)
struct JellyfinClientTests {
    private let serverURL: URL = {
        guard let url = URL(string: "https://jellyfin.example") else {
            fatalError("The test server URL must be valid.")
        }
        return url
    }()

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
    func forgetsWherePlaybackStopped() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/UserItems/film/UserData")
            #expect(request.url?.query() == "userId=user-id")
            #expect(request.httpMethod == "POST")
            let body = try #require(request.bodyData())
            // Anything else in the request would change it too, such as whether this is a favorite.
            #expect(try JSONSerialization.jsonObject(with: body) as? [String: Int] == ["PlaybackPositionTicks": 0])
            return response(to: request, json: #"{"PlaybackPositionTicks":0,"Played":false,"IsFavorite":true}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let result = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).forgetPosition(of: "film")
        #expect(result == UserData(playbackPositionTicks: 0, played: false, isFavorite: true))
    }

    @Test
    func findsEverythingWithAPerson() async throws {
        URLProtocolStub.handler = { request in
            let query = request.url?.query() ?? ""
            #expect(request.url?.path == "/Items")
            #expect(query.contains("personIds=person"))
            #expect(query.contains("recursive=true"))
            #expect(query.contains("includeItemTypes=Movie"))
            return response(to: request, json: #"{"Items":[{"Id":"film","Name":"Film"}],"TotalRecordCount":1}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let page = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).itemPage(personID: "person", itemTypes: ["Movie"])
        #expect(page.items.map(\.id) == ["film"])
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

    @Test
    func loadsLibrariesItemsAndDetails() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
            #expect(request.value(forHTTPHeaderField: "X-Emby-Authorization") == nil)
            #expect(request.value(forHTTPHeaderField: "X-MediaBrowser-Token") == nil)

            switch request.url?.path {
            case "/UserViews":
                #expect(request.url?.query()?.contains("userId=user-id") == true)
                return response(to: request, json: itemsJSON)
            case "/Items":
                let query = request.url?.query() ?? ""
                #expect(query.contains("userId=user-id"))
                #expect(query.contains("sortBy=SortName"))
                if query.contains("parentId=library-id") {
                    #expect(query.contains("recursive=false"))
                } else if query.contains("searchTerm=matrix") {
                    #expect(query.contains("searchTerm=matrix"))
                    #expect(query.contains("recursive=true"))
                } else {
                    #expect(query.contains("recursive=false"))
                }
                return response(to: request, json: itemsJSON)
            case "/UserItems/Resume":
                #expect(request.url?.query()?.contains("mediaTypes=Video") == true)
                #expect(request.url?.query()?.contains("enableUserData=true") == true)
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"resume-id","Name":"Episode","Type":"Episode","SeriesName":"Show","ParentIndexNumber":2,"IndexNumber":5,"RunTimeTicks":3600000000,"UserData":{"PlaybackPositionTicks":600000000,"PlayedPercentage":16.7,"Played":false}}],"TotalRecordCount":1}"#
                )
            case "/Shows/NextUp":
                #expect(request.url?.query()?.contains("enableResumable=true") == true)
                #expect(request.url?.query()?.contains("enableRewatching=false") == true)
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"next-up-id","Name":"Next Episode","Type":"Episode","SeriesName":"Show","SeriesId":"series-id","ParentIndexNumber":2,"IndexNumber":6,"RunTimeTicks":27000000000,"UserData":{"PlaybackPositionTicks":0,"PlayedPercentage":0,"Played":false}}],"TotalRecordCount":1}"#
                )
            case "/Items/movie-id":
                #expect(request.url?.query()?.contains("userId=user-id") == true)
                #expect(request.url?.query()?.contains("People") == true)
                return response(
                    to: request,
                    json: #"{"Id":"movie-id","Name":"Movie","Type":"Movie","RunTimeTicks":7200000000}"#
                )
            default:
                Issue.record("Unexpected request: \(request.url?.absoluteString ?? "")")
                return response(to: request, status: 404)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.libraries().map(\.id) == ["movie-id"])
        #expect(try await client.itemPage().items.map(\.name) == ["Movie"])
        #expect(try await client.itemPage(parentID: "library-id").items.map(\.name) == ["Movie"])
        #expect(try await client.itemPage(searchTerm: "matrix").items.map(\.name) == ["Movie"])
        let resumeItem = try #require(await client.resumeItems().first)
        #expect(resumeItem.episodeLabel == "Show · S2 E5")
        #expect(resumeItem.nameInSeason == "5. \(resumeItem.name)")
        #expect(resumeItem.remainingDuration == "5m left")
        let nextUpItem = try #require(await client.nextUpItems().first)
        #expect(nextUpItem.episodeLabel == "Show · S2 E6")
        #expect(nextUpItem.duration == "45m")
        #expect(nextUpItem.userData?.played == false)
        let currentEpisode = JellyfinItem(
            id: "current-episode",
            name: "Current Episode",
            type: "Episode",
            overview: nil,
            productionYear: nil,
            seriesName: "Show",
            runTimeTicks: nil,
            imageTags: nil,
            backdropImageTags: nil,
            userData: nil
        )
        #expect(try await client.nextEpisode(after: currentEpisode)?.name == "Next Episode")
        #expect(try await client.item(id: "movie-id").duration == "12m")
    }

    @Test(arguments: [true, false])
    func findsTheEpisodeAfterTheCurrentOne(hasFollowingEpisode: Bool) async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/Shows/series-id/Episodes")
            #expect(request.url?.query()?.contains("startItemId=episode-1") == true)
            let following = hasFollowingEpisode ? #",{"Id":"episode-2","Name":"Second","Type":"Episode"}"# : ""
            return response(
                to: request,
                json: #"{"Items":[{"Id":"episode-1","Name":"First","Type":"Episode"}\#(following)],"TotalRecordCount":2}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let current = JellyfinItem(
            id: "episode-1", name: "First", type: "Episode", overview: nil,
            productionYear: nil, seriesID: "series-id", runTimeTicks: nil,
            imageTags: nil, backdropImageTags: nil, userData: nil
        )
        #expect(try await client.nextEpisode(after: current)?.id == (hasFollowingEpisode ? "episode-2" : nil))
    }

    @Test
    func seasonsWithoutAPosterUseTheirShows() throws {
        func season(_ more: String) throws -> JellyfinItem {
            try JSONDecoder().decode(JellyfinItem.self, from: Data("""
            {"Id":"season-id","Name":"Season 1","Type":"Season","SeriesId":"series-id"\(more)}
            """.utf8))
        }
        let withoutPoster = try season(#","SeriesPrimaryImageTag":"poster""#)
        #expect(withoutPoster.artworkSource.id == "series-id")
        #expect(withoutPoster.artworkSource.imageTags == ["Primary": "poster"])
        let withPoster = try season(#","SeriesPrimaryImageTag":"poster","ImageTags":{"Primary":"own"}"#)
        #expect(withPoster.artworkSource == withPoster)
        let withNeither = try season("")
        #expect(withNeither.artworkSource == withNeither)
    }

    @Test(arguments: [("movies", "film"), ("tvshows", "tv"), ("music", "music.note"), ("homevideos", "rectangle.stack")])
    func librariesWithoutAPictureShowWhatIsInThem(collectionType: String, symbol: String) throws {
        let library = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"library-id","Name":"Library","Type":"CollectionFolder","CollectionType":"\(collectionType)"}
        """.utf8))
        #expect(library.placeholderSymbol == symbol)
    }

    @Test
    func songsUseTheirAlbumCover() async throws {
        let song = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"song-id","Name":"First Light","Type":"Audio","AlbumId":"album-id","AlbumPrimaryImageTag":"cover"}
        """.utf8))
        #expect(song.artworkSource.imageTags == ["Primary": "cover"])
        URLProtocolStub.handler = { request in
            #expect(request.url?.path.hasSuffix("/Items/album-id/Images/Primary") == true)
            return response(to: request, json: "cover")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(String(bytes: try await client.artworkData(for: song), encoding: .utf8) == "cover")

        let songWithItsOwnPicture = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"song-id","Name":"First Light","Type":"Audio","AlbumId":"album-id","ImageTags":{"Primary":"own"}}
        """.utf8))
        #expect(songWithItsOwnPicture.artworkSource == songWithItsOwnPicture)
        #expect(playbackItem().artworkSource == playbackItem())
    }

    @Test
    func wideArtworkFallsBackToTheMainPicture() async throws {
        URLProtocolStub.handler = { request in
            let isBackdrop = request.url?.path.hasSuffix("/Images/Backdrop") == true
            return response(to: request, status: isBackdrop ? 404 : 200, json: "main picture")
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let data = try await client.artworkData(for: playbackItem(), type: "Backdrop")
        #expect(String(bytes: data, encoding: .utf8) == "main picture")

        URLProtocolStub.handler = { response(to: $0, status: 404) }
        await #expect(throws: JellyfinClientError.requestFailed(404)) {
            try await client.artworkData(for: playbackItem(), type: "Backdrop")
        }
    }

    @Test
    func wideCardsPreferPicturesThatIncludeTheTitle() async throws {
        URLProtocolStub.handler = { response(to: $0, json: $0.url?.path ?? "") }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        func path(_ details: String) async throws -> String? {
            let item = try JSONDecoder().decode(
                JellyfinItem.self,
                from: Data(#"{"Id":"id","Name":"Name","Type":"Episode",\#(details)}"#.utf8)
            )
            return String(bytes: try await client.artworkData(for: item, type: "Wide"), encoding: .utf8)
        }

        let ownPicture = try await path(#""ImageTags":{"Thumb":"a","Primary":"b"},"BackdropImageTags":["c"]"#)
        #expect(ownPicture?.hasSuffix("/Items/id/Images/Thumb") == true)
        let showPicture = try await path(#""ImageTags":{"Primary":"b"},"ParentThumbItemId":"show","ParentThumbImageTag":"d""#)
        #expect(showPicture?.hasSuffix("/Items/show/Images/Thumb") == true)
        let scene = try await path(#""ImageTags":{"Primary":"b"},"BackdropImageTags":["c"]"#)
        #expect(scene?.hasSuffix("/Items/id/Images/Backdrop") == true)
        let mainPicture = try await path(#""ImageTags":{"Primary":"b"},"BackdropImageTags":[]"#)
        #expect(mainPicture?.hasSuffix("/Items/id/Images/Primary") == true)
    }

    @Test
    func episodesBorrowTheirShowsSceneAndLogo() async throws {
        URLProtocolStub.handler = { response(to: $0, json: $0.url?.path ?? "") }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        func item(_ details: String) throws -> JellyfinItem {
            try JSONDecoder().decode(
                JellyfinItem.self,
                from: Data(#"{"Id":"id","Name":"Name","Type":"Episode",\#(details)}"#.utf8)
            )
        }
        func path(_ data: Data?) -> String { data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "" }

        let episode = try item(
            #""ImageTags":{"Primary":"a"},"ParentBackdropItemId":"show","ParentBackdropImageTags":["b"],"#
                + #""ParentLogoItemId":"show","ParentLogoImageTag":"c""#
        )
        #expect(path(try await client.artworkData(for: episode, type: "Backdrop")).hasSuffix("/Items/show/Images/Backdrop"))
        #expect(path(try await client.logoData(for: episode)).hasSuffix("/Items/show/Images/Logo"))
        let movie = try item(#""ImageTags":{"Logo":"a","Thumb":"b"},"BackdropImageTags":["c"]"#)
        #expect(path(try await client.artworkData(for: movie, type: "Backdrop")).hasSuffix("/Items/id/Images/Backdrop"))
        #expect(path(try await client.logoData(for: movie)).hasSuffix("/Items/id/Images/Logo"))
        // The logo of a title without one is its name, so nothing is requested.
        #expect(try await client.logoData(for: playbackItem()) == nil)
    }

    @Test
    func genresFromEveryLibraryOpenMoviesAndShows() async throws {
        URLProtocolStub.handler = { request in
            let query = request.url?.query() ?? ""
            #expect(query.contains("includeItemTypes=Movie,Series"))
            if request.url?.path == "/Items" {
                #expect(query.contains("recursive=true"))
                #expect(query.contains("genres=Adventure"))
            }
            return response(to: request, json: #"{"Items":[{"Id":"a","Name":"Adventure"}],"TotalRecordCount":1}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.genres() == ["Adventure"])
        #expect(try await client.itemPage(filters: LibraryFilters(genre: "Adventure")).items.count == 1)
    }

    @Test
    func aShowPlaysTheNextEpisodeOrElseItsFirst() async throws {
        func item(_ id: String, _ type: String, index: Int? = nil) -> JellyfinItem {
            JellyfinItem(
                id: id, name: id, type: type, overview: nil, productionYear: nil, indexNumber: index,
                runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
            )
        }
        let show = item("show", "Series")
        let seasons = [item("specials", "Season", index: 0), item("one", "Season", index: 1)]
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        defer { URLProtocolStub.handler = nil }

        URLProtocolStub.handler = { request in
            #expect(request.url?.query()?.contains("seriesId=show") == true)
            return response(to: request, json: #"{"Items":[{"Id":"next","Name":"Next"}],"TotalRecordCount":1}"#)
        }
        #expect(try await client.episodeToPlay(in: show, seasons: seasons)?.id == "next")

        URLProtocolStub.handler = { request in
            guard request.url?.path == "/Shows/show/Episodes" else {
                return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
            }
            #expect(request.url?.query()?.contains("seasonId=one") == true)
            return response(to: request, json: #"{"Items":[{"Id":"first","Name":"First"}],"TotalRecordCount":1}"#)
        }
        #expect(try await client.episodeToPlay(in: show, seasons: seasons)?.id == "first")
        #expect(try await client.episodeToPlay(in: show, seasons: []) == nil)
    }

    @Test
    func leavesOutLibrariesTheAppCannotShow() async throws {
        URLProtocolStub.handler = { request in
            response(to: request, json: """
            {"Items":[
              {"Id":"movies","Name":"Movies","CollectionType":"movies"},
              {"Id":"tv","Name":"Live TV","CollectionType":"livetv"},
              {"Id":"books","Name":"Books","CollectionType":"books"},
              {"Id":"playlists","Name":"Playlists","CollectionType":"playlists"},
              {"Id":"mixed","Name":"Everything"}
            ],"TotalRecordCount":5}
            """)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.libraries().map(\.id) == ["movies", "mixed"])
    }

    @Test
    func loadsAProfilesPicture() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/UserImage")
            #expect(request.url?.query()?.contains("userId=") == true)
            // Another profile's server may not be the one that answers here.
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return response(to: request, json: "picture")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.profilePictureData() == Data("picture".utf8))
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
    func newEpisodesUseTheirShowsPoster() throws {
        let episode = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"episode","Name":"Pilot","Type":"Episode","SeriesId":"show","SeriesName":"Show","SeriesPrimaryImageTag":"a"}
        """.utf8))
        #expect(episode.posterSource.id == "show")
        #expect(episode.posterSource.imageTags == ["Primary": "a"])
        #expect(playbackItem().posterSource == playbackItem())
    }

    @Test
    func homeSkipsLibrariesWithoutTitlesOfTheirOwn() throws {
        func hasNewTitles(_ kind: String) throws -> Bool {
            try JSONDecoder().decode(
                JellyfinItem.self,
                from: Data(#"{"Id":"id","Name":"Name","CollectionType":"\#(kind)"}"#.utf8)
            ).hasNewTitles
        }
        #expect(try hasNewTitles("movies"))
        #expect(try hasNewTitles("tvshows"))
        #expect(try !hasNewTitles("boxsets"))
        #expect(try !hasNewTitles("livetv"))
    }

    @Test
    func reusesSavedArtworkUntilTheServerChangesIt() async throws {
        let picture = Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        ) ?? Data()
        URLProtocolStub.handler = { request in
            let (response, _) = response(to: request)
            return (response, picture)
        }
        defer { URLProtocolStub.handler = nil }
        let cache = ArtworkCache(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession(), artworkCache: cache)
        #expect(try await client.imageData(for: item(posterTag: "first")) == picture)

        URLProtocolStub.handler = { response(to: $0, status: 404) }
        #expect(try await client.imageData(for: item(posterTag: "first")) == picture)
        for tag in ["second", nil] {
            await #expect(throws: JellyfinClientError.requestFailed(404)) {
                try await client.imageData(for: item(posterTag: tag))
            }
        }
        await cache.removeAll()
    }

    @Test
    func preparedArtworkIsTheOneThatIsShownLater() async throws {
        let picture = Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        ) ?? Data()
        URLProtocolStub.handler = { (response(to: $0).0, picture) }
        defer { URLProtocolStub.handler = nil }
        let cache = ArtworkCache(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession(), artworkCache: cache)
        let movie = JellyfinItem(
            id: "movie-id", name: "Movie", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: ["Primary": "a", "Logo": "b"], backdropImageTags: ["c"], userData: nil
        )
        for type in ["Primary", "Wide", "Backdrop", "Logo"] {
            try await client.prepareArtwork(for: movie, type: type)
        }

        URLProtocolStub.handler = { response(to: $0, status: 404) }
        for type in ["Primary", "Wide", "Backdrop"] {
            #expect(try await client.artworkData(for: movie, type: type) == picture)
        }
        #expect(try await client.logoData(for: movie, maxWidth: 600) == picture)
        // Nothing could tell whether a picture without a tag is still the right one.
        try await client.prepareArtwork(for: item(posterTag: nil))
        await cache.removeAll()
    }

    private func item(posterTag: String?) -> JellyfinItem {
        JellyfinItem(
            id: "movie-id", name: "Movie", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: posterTag.map { ["Primary": $0] }, backdropImageTags: nil, userData: nil
        )
    }

    @Test(arguments: [
        ("Movie", "film"), ("Episode", "tv"), ("Audio", "music.note"), ("BoxSet", "rectangle.stack")
    ])
    func choosesAPlaceholderForMissingArtwork(type: String, symbol: String) {
        let item = JellyfinItem(
            id: "id", name: "Name", type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        #expect(item.placeholderSymbol == symbol)
    }

    @Test(arguments: [
        ("Intro", "Skip Intro"), ("Recap", "Skip Recap"), ("Preview", "Skip Preview"),
        ("Outro", "Skip Credits"), ("Commercial", nil)
    ] as [(String, String?)])
    func namesWhatEachSkipButtonSkips(type: String, title: String?) {
        #expect(PlaybackSegment(id: "id", type: type, startTicks: 0, endTicks: 1).actionTitle == title)
    }

    @Test
    func describesSongsAndEpisodesOnTheLockScreen() {
        func item(type: String, seriesName: String? = nil, artists: [String]? = nil) -> JellyfinItem {
            JellyfinItem(
                id: "id", name: "Name", type: type, overview: nil, productionYear: nil,
                seriesName: seriesName, artists: artists, runTimeTicks: nil,
                imageTags: nil, backdropImageTags: nil, userData: nil
            )
        }
        #expect(item(type: "Audio", artists: ["One", "Two"]).nowPlayingArtist == "One, Two")
        #expect(item(type: "Audio", artists: []).nowPlayingArtist == nil)
        #expect(item(type: "Episode", seriesName: "Show").nowPlayingArtist == "Show")
        #expect(item(type: "Movie").nowPlayingArtist == nil)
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
    func searchesOneKindOfItemAtATime() async throws {
        URLProtocolStub.handler = { request in
            let query = request.url?.query() ?? ""
            #expect(query.contains("searchTerm=light"))
            #expect(query.contains("includeItemTypes=MusicArtist,MusicAlbum,Audio"))
            #expect(query.contains("recursive=true"))
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.itemPage(searchTerm: "light", itemTypes: SearchGroup.music.itemTypes).items.isEmpty)
        let types = SearchGroup.allCases.flatMap(\.itemTypes)
        #expect(Set(types).count == types.count)
        #expect(Set(SearchGroup.allCases.map(\.title)).count == SearchGroup.allCases.count)
    }

    @Test
    func requestsOnePageAtATime() async throws {
        URLProtocolStub.handler = { request in
            let query = request.url?.query() ?? ""
            #expect(query.contains("startIndex=100"))
            #expect(query.contains("limit=50"))
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":120}"#)
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.itemPage(startIndex: 100, limit: 50).totalRecordCount == 120)
        #expect(try await client.musicArtistPage(startIndex: 100, limit: 50).totalRecordCount == 120)
        #expect(try await client.musicAlbumPage(startIndex: 100, limit: 50).totalRecordCount == 120)
        #expect(try await client.musicSongPage(startIndex: 100, limit: 50).totalRecordCount == 120)
    }

    @Test
    func updatesUserStateAndLoadsRelatedItems() async throws {
        URLProtocolStub.handler = { request in
            switch request.url?.path {
            case "/UserPlayedItems/movie-id":
                #expect(request.httpMethod == "POST")
                return response(
                    to: request,
                    json: #"{"PlaybackPositionTicks":0,"Played":true,"PlayedPercentage":100,"IsFavorite":false}"#
                )
            case "/UserFavoriteItems/movie-id":
                #expect(request.httpMethod == "DELETE")
                return response(
                    to: request,
                    json: #"{"PlaybackPositionTicks":0,"Played":false,"PlayedPercentage":0,"IsFavorite":false}"#
                )
            case "/Items/movie-id/Similar":
                #expect(request.url?.query()?.contains("limit=12") == true)
                return response(to: request, json: itemsJSON)
            case "/Shows/series-id/Seasons":
                #expect(request.url?.query()?.contains("enableUserData=true") == true)
                return response(to: request, json: itemsJSON)
            default:
                return response(to: request, status: 404)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.setPlayed(true, for: "movie-id").played == true)
        #expect(try await client.setFavorite(false, for: "movie-id").isFavorite == false)
        #expect(try await client.similarItems(to: "movie-id").first?.id == "movie-id")
        #expect(try await client.seasons(for: "series-id").first?.id == "movie-id")
    }

    @Test
    func listsTrailersAndExtrasThatAreWorthWatching() async {
        URLProtocolStub.handler = { request in
            switch request.url?.path {
            case "/Items/film/LocalTrailers":
                response(to: request, json: #"[{"Id":"t","Name":"Trailer","Type":"Trailer","ExtraType":"Trailer"}]"#)
            case "/Items/film/SpecialFeatures":
                response(to: request, json: #"""
                    [{"Id":"d","Name":"The Lost Field","Type":"Video","ExtraType":"DeletedScene","RunTimeTicks":400000000,
                    "ImageTags":{"Primary":"p"},"BackdropImageTags":["b"]},
                    {"Id":"s","Name":"Sample","Type":"Video","ExtraType":"Sample"},
                    {"Id":"m","Name":"Theme","Type":"Audio","ExtraType":"ThemeSong"}]
                    """#)
            case "/Items/show/LocalTrailers":
                response(to: request, json: #"[{"Id":"t","Name":"First Look","Type":"Trailer","ExtraType":"Trailer"}]"#)
            default:
                response(to: request, status: 500)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let extras = await client.extras(for: "film")
        #expect(extras.map(\.id) == ["t", "d"])
        // "Trailer · Trailer" would say the same thing twice.
        #expect(extras.map(\.extraLabel) == [nil, "Deleted Scene"])
        #expect(extras.last?.wideArtwork.type == "Primary")
        #expect(extras.last?.duration == "1m")

        // A problem with one part keeps the other.
        #expect(await client.extras(for: "show").map(\.extraLabel) == ["Trailer"])
        #expect(await client.extras(for: "other").isEmpty)
    }

    @Test
    func appliesLibraryFiltersAndLoadsFilterOptions() async throws {
        URLProtocolStub.handler = { request in
            if request.url?.path == "/Items" {
                let query = request.url?.query() ?? ""
                #expect(query.contains("genres=Adventure"))
                #expect(query.contains("studios=Cinewisp%20Studios"))
                #expect(query.contains("years=2025"))
                #expect(query.contains("isFavorite=true"))
                #expect(query.contains("isPlayed=false"))
                #expect(query.contains("sortBy=CommunityRating"))
                #expect(query.contains("sortOrder=Descending"))
                #expect(query.contains("includeItemTypes=BoxSet"))
                return response(to: request, json: itemsJSON)
            }
            return response(
                to: request,
                json: request.url?.path == "/Years"
                    ? #"{"Items":[{"Id":"2025","Name":"2025"}],"TotalRecordCount":1}"#
                    : itemsJSON
            )
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let filters = LibraryFilters(
            sort: .rating,
            watch: .unwatched,
            favoritesOnly: true,
            genre: "Adventure",
            studio: "Cinewisp Studios",
            year: 2025,
            collectionsOnly: true
        )
        #expect(try await client.itemPage(parentID: "movies", filters: filters).items.first?.id == "movie-id")
        let options = try await client.filterOptions(parentID: "movies")
        #expect(options.genres == ["Movie"])
        #expect(options.studios == ["Movie"])
        #expect(options.years == [2025])
    }

    @Test
    func loadsLatestMediaAndFeaturedCollections() async throws {
        URLProtocolStub.handler = { request in
            if request.url?.path == "/Items/Latest" {
                #expect(request.url?.query()?.contains("parentId=library-id") == true)
                return response(
                    to: request,
                    json: #"[{"Id":"latest-id","Name":"Latest Movie","Type":"Movie"}]"#
                )
            }
            #expect(request.url?.query()?.contains("includeItemTypes=BoxSet") == true)
            return response(
                to: request,
                json: #"{"Items":[{"Id":"collection-id","Name":"Favorites","Type":"BoxSet"}],"TotalRecordCount":1}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.latestItems(in: "library-id").first?.id == "latest-id")
        #expect(try await client.featuredCollections().first?.id == "collection-id")
    }

    @Test
    func managesPlaylistsWithJellyfinContracts() async throws {
        URLProtocolStub.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/Items"):
                #expect(request.url?.query()?.contains("includeItemTypes=Playlist") == true)
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"playlist","Name":"Favorites","Type":"Playlist"}],"TotalRecordCount":1}"#
                )
            case ("GET", "/Playlists/playlist/Items"):
                #expect(request.url?.query()?.contains("enableUserData=true") == true)
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"movie","PlaylistItemId":"entry","Name":"Movie","Type":"Movie"}],"TotalRecordCount":1}"#
                )
            case ("POST", "/Playlists"):
                let body = try #require(request.bodyData())
                let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
                #expect(payload["Name"] as? String == "Weekend")
                #expect(payload["UserId"] as? String == "user-id")
                #expect(payload["Ids"] as? [String] == ["movie"])
                return response(to: request, json: #"{"Id":"new-playlist"}"#)
            case ("POST", "/Playlists/playlist"):
                let body = try #require(request.bodyData())
                let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
                #expect(payload["Name"] as? String == "Renamed")
                return response(to: request, json: "{}")
            case ("DELETE", "/Items/playlist"):
                return response(to: request, json: "{}")
            case ("POST", "/Playlists/playlist/Items"):
                #expect(request.url?.query()?.contains("ids=movie-2") == true)
                return response(to: request, json: "{}")
            case ("DELETE", "/Playlists/playlist/Items"):
                #expect(request.url?.query()?.contains("entryIds=entry") == true)
                return response(to: request, json: "{}")
            case ("POST", "/Playlists/playlist/Items/entry/Move/0"):
                return response(to: request, json: "{}")
            default:
                Issue.record("Unexpected request: \(request.httpMethod ?? "") \(request.url?.path ?? "")")
                return response(to: request, status: 500)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.playlists().first?.id == "playlist")
        let items = try await client.playlistItems("playlist")
        #expect(items.first?.playlistItemID == "entry")
        #expect(items.first?.copy(name: "Renamed").name == "Renamed")
        #expect(items.first?.copy(name: "Renamed").copy(name: items.first?.name) == items.first)
        #expect(try await client.createPlaylist(name: "Weekend", itemIDs: ["movie"]) == "new-playlist")
        try await client.renamePlaylist("playlist", name: "Renamed")
        try await client.deletePlaylist("playlist")
        try await client.add(["movie-2"], toPlaylist: "playlist")
        try await client.remove(["entry"], fromPlaylist: "playlist")
        try await client.movePlaylistEntry("entry", in: "playlist", to: 0)
    }

    @Test
    func authorizesMediaRequestsWithStandardHeaderOnly() throws {
        let client = JellyfinClient(session: session())

        let headers = client.mediaRequestHeaders

        #expect(Set(headers.keys) == ["Authorization"])
        let authorization = try #require(headers["Authorization"])
        #expect(authorization.hasPrefix("MediaBrowser "))
        #expect(authorization.contains("Client=\"Cinewisp\""))
        #expect(authorization.contains("Token=\"secret token\""))
    }

    @Test
    func addsTheSignInToAddressesForAnotherScreen() throws {
        let client = JellyfinClient(session: session())
        func address(_ value: String) throws -> String {
            client.addressForAnotherScreen(try #require(URL(string: value))).absoluteString
        }

        #expect(try address("https://library.test/Videos/a/stream") == "https://library.test/Videos/a/stream?ApiKey=secret%20token")
        #expect(try address("https://library.test/a.m3u8?Tag=a%2Bb") == "https://library.test/a.m3u8?Tag=a%2Bb&ApiKey=secret%20token")
        // The server already added it.
        #expect(try address("https://library.test/a.m3u8?ApiKey=x") == "https://library.test/a.m3u8?ApiKey=x")
        #expect(try address("https://library.test/a.m3u8?api_key=x") == "https://library.test/a.m3u8?api_key=x")
        #expect(try address("file:///movie.mp4") == "file:///movie.mp4")
    }

    @Test
    func buildsAuthenticatedImageURLs() throws {
        let client = JellyfinClient(session: session())
        let movie = JellyfinItem(
            id: "movie",
            name: "Movie",
            type: "Movie",
            overview: nil,
            productionYear: nil,
            runTimeTicks: nil,
            imageTags: nil,
            backdropImageTags: nil,
            userData: nil
        )

        let image = try #require(client.imageURL(for: movie))

        #expect(image.path == "/Items/movie/Images/Primary")
        #expect(image.query()?.contains("maxWidth=600") == true)
        #expect(image.query()?.contains("quality=90") == true)
        #expect(image.query()?.contains("api_key=") == false)

        let request = try #require(client.imageRequest(for: movie))
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
        #expect(request.url?.query()?.contains("api_key=") == false)
    }

    @Test
    func browsesMusicWithArtistAndAlbumScopes() async throws {
        URLProtocolStub.handler = { request in
            let url = try #require(request.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map {
                ($0.name, $0.value ?? "")
            })
            #expect(query["userId"] == "user-id")
            switch url.path {
            case "/Artists":
                #expect(query["sortBy"] == "SortName")
                return response(to: request, json: #"{"Items":[{"Id":"artist","Name":"Artist","Type":"MusicArtist"}],"TotalRecordCount":1}"#)
            case "/Items":
                if query["includeItemTypes"] == "MusicAlbum" {
                    #expect(query["artistIds"] == "artist")
                    #expect(query["recursive"] == "true")
                    return response(to: request, json: #"{"Items":[{"Id":"album","Name":"Album","Type":"MusicAlbum"}],"TotalRecordCount":1}"#)
                }
                #expect(query["includeItemTypes"] == "Audio")
                #expect(query["parentId"] == "album")
                #expect(query["sortBy"] == "ParentIndexNumber,IndexNumber,SortName")
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"song","Name":"Song","Type":"Audio","Artists":["Artist"],"Album":"Album"}],"TotalRecordCount":1}"#
                )
            default:
                Issue.record("Unexpected music request path")
                return response(to: request, status: 404)
            }
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.musicArtistPage().items.first?.name == "Artist")
        #expect(try await client.musicAlbumPage(artistID: "artist").items.first?.name == "Album")
        let song = try #require(await client.musicSongPage(albumID: "album").items.first)
        #expect(song.artists == ["Artist"])
        #expect(song.album == "Album")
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

    @Test
    func negotiatesAudioPlaybackUsingAudioStream() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/Items/song/PlaybackInfo")
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let profile = try #require(payload["DeviceProfile"] as? [String: Any])
            let direct = try #require(profile["DirectPlayProfiles"] as? [[String: Any]])
            let transcoding = try #require(profile["TranscodingProfiles"] as? [[String: Any]])
            #expect(direct.contains { $0["Type"] as? String == "Audio" })
            #expect(transcoding.contains { $0["Type"] as? String == "Audio" })
            return response(
                to: request,
                json: #"{"PlaySessionId":"session","MediaSources":[{"Id":"source","Container":"mp3","SupportsDirectPlay":true}]}"#
            )
        }
        defer { URLProtocolStub.handler = nil }
        let song = JellyfinItem(
            id: "song", name: "Song", type: "Audio", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        let plan = try await JellyfinClient(
            session: session(), urlSession: stubbedURLSession()
        ).playbackPlan(for: song)
        #expect(plan.url.path == "/Audio/song/stream")
        #expect(plan.playMethod == "DirectPlay")
    }

    @Test
    func browsesAllMusicAndHandlesEmptyLibraries() async throws {
        URLProtocolStub.handler = { request in
            let url = try #require(request.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map {
                ($0.name, $0.value ?? "")
            })
            #expect(url.path == "/Items")
            #expect(query["parentId"] == nil)
            #expect(query["artistIds"] == nil)
            #expect(["MusicAlbum", "Audio"].contains(query["includeItemTypes"] ?? ""))
            #expect(query["sortBy"] == "SortName")
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.musicAlbumPage().items.isEmpty)
        #expect(try await client.musicSongPage().items.isEmpty)
    }

    @Test
    func usesServerTranscodeForUnsupportedAudio() async throws {
        URLProtocolStub.handler = { request in
            response(
                to: request,
                json: #"{"PlaySessionId":"session","MediaSources":[{"Id":"source","SupportsDirectPlay":false,"SupportsTranscoding":true,"TranscodingUrl":"/Audio/song/stream.mp3"}]}"#
            )
        }
        defer { URLProtocolStub.handler = nil }
        let song = JellyfinItem(
            id: "song", name: "Song", type: "Audio", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        let plan = try await JellyfinClient(
            session: session(), urlSession: stubbedURLSession()
        ).playbackPlan(for: song)
        #expect(plan.url.path == "/Audio/song/stream.mp3")
        #expect(plan.playMethod == "Transcode")
    }

    @Test
    func negotiatesDirectPlayBeforeTranscoding() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/Items/movie-id/PlaybackInfo")
            #expect(request.httpMethod == "POST")
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(payload["UserId"] as? String == "user-id")
            #expect(payload["StartTimeTicks"] as? Int64 == 123_456)
            #expect(payload["MediaSourceId"] as? String == "source-id")
            #expect(payload["AudioStreamIndex"] as? Int == 1)
            #expect(payload["SubtitleStreamIndex"] as? Int == -1)
            #expect(payload["EnableDirectPlay"] as? Bool == true)
            #expect((payload["DeviceProfile"] as? [String: Any])?["Name"] as? String == "Apple AVPlayer")
            return response(
                to: request,
                json: """
                {
                  "PlaySessionId": "session-id",
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "Container": "mp4",
                      "DefaultAudioStreamIndex": 1,
                      "DefaultSubtitleStreamIndex": 3,
                      "SupportsDirectPlay": true,
                      "SupportsDirectStream": false,
                      "SupportsTranscoding": true,
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8",
                      "MediaStreams": [
                        {"Type":"Video","Index":0},
                        {"Type":"Audio","Index":1,"LocalizedLanguage":"English","IsDefault":true},
                        {"Type":"Audio","Index":2,"Title":"Director's commentary","Language":"eng"},
                        {"Type":"Subtitle","Index":3,"LocalizedLanguage":"English","IsDefault":true},
                        {"Type":"Subtitle","Index":4,"Language":"spa"}
                      ]
                    }
                  ]
                }
                """
            )
        }
        defer { URLProtocolStub.handler = nil }

        let plan = try await JellyfinClient(
            session: session(),
            urlSession: stubbedURLSession()
        ).playbackPlan(
            for: playbackItem(),
            startTimeTicks: 123_456,
            audioStreamIndex: 1,
            subtitleStreamIndex: -1,
            mediaSourceID: "source-id"
        )

        #expect(plan.itemID == "movie-id")
        #expect(plan.mediaSourceID == "source-id")
        #expect(plan.playSessionID == "session-id")
        #expect(plan.playMethod == "DirectPlay")
        #expect(plan.startTimeTicks == 123_456)
        #expect(plan.audioTracks.map(\.name) == ["English", "Director's commentary"])
        #expect(plan.subtitleTracks.map(\.name) == ["English", "spa"])
        #expect(plan.selectedAudioIndex == 1)
        #expect(plan.selectedSubtitleIndex == -1)
        #expect(plan.url.path == "/Videos/movie-id/stream")
        #expect(plan.url.query()?.contains("static=true") == true)
        #expect(plan.url.query()?.contains("mediaSourceId=source-id") == true)
        #expect(plan.url.query()?.contains("api_key=") == false)
    }

    @Test(arguments: [(requested: 2, serverDefault: 1), (requested: nil, serverDefault: 2)] as [(requested: Int?, serverDefault: Int)])
    func preparesAStreamWhenTheChosenAudioIsNotTheFileDefault(requested: Int?, serverDefault: Int) async throws {
        URLProtocolStub.handler = { request in
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let allowsDirectPlay = payload["EnableDirectPlay"] as? Bool == true
            if !allowsDirectPlay {
                #expect(payload["MediaSourceId"] as? String == "source-id")
                #expect(payload["AudioStreamIndex"] as? Int == 2)
            }
            return response(
                to: request,
                json: """
                {
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "DefaultAudioStreamIndex": \(serverDefault),
                      "SupportsDirectPlay": \(allowsDirectPlay),
                      "SupportsTranscoding": true,
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8?AudioStreamIndex=2",
                      "MediaStreams": [
                        {"Type":"Audio","Index":1,"IsDefault":true},
                        {"Type":"Audio","Index":2}
                      ]
                    }
                  ]
                }
                """
            )
        }
        defer { URLProtocolStub.handler = nil }

        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession())
            .playbackPlan(for: playbackItem(), audioStreamIndex: requested)

        #expect(plan.playMethod == "Transcode")
        #expect(plan.selectedAudioIndex == 2)
        #expect(plan.url.query()?.contains("AudioStreamIndex=2") == true)
    }

    @Test
    func requestsTextSubtitlesInsideTheStream() throws {
        let data = try JSONEncoder().encode(DeviceProfile())
        let profile = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let subtitles = try #require(profile["SubtitleProfiles"] as? [[String: String]])
        #expect(subtitles == [["Format": "vtt", "Method": "Hls"]])
    }

    @Test(arguments: [
        SubtitleChoice(requested: nil, serverDefault: nil, codecs: [DeviceScreen.current.streamedCodecs]),
        SubtitleChoice(requested: -1, serverDefault: 3, codecs: [DeviceScreen.current.streamedCodecs]),
        SubtitleChoice(requested: 3, serverDefault: nil, codecs: [DeviceScreen.current.streamedCodecs], isCorrected: true),
        SubtitleChoice(requested: nil, serverDefault: 3, codecs: [DeviceScreen.current.streamedCodecs], isCorrected: true),
        SubtitleChoice(usesServerPlaylists: true, requested: nil, serverDefault: nil, codecs: [DeviceScreen.current.streamedCodecs]),
        SubtitleChoice(usesServerPlaylists: true, requested: 3, serverDefault: nil, codecs: ["h264"]),
        SubtitleChoice(usesServerPlaylists: true, requested: nil, serverDefault: 3, codecs: [DeviceScreen.current.streamedCodecs, "h264"])
    ])
    fileprivate func subtitlesOnlyChangeTheVideoWhenTheServerMustTimeThem(_ choice: SubtitleChoice) async throws {
        let requestedCodecs = LockedValue<[String]>([])
        URLProtocolStub.handler = { request in
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let profile = try #require(payload["DeviceProfile"] as? [String: Any])
            let video = try #require((profile["TranscodingProfiles"] as? [[String: Any]])?.first)
            let codec = try #require(video["VideoCodec"] as? String)
            #expect(video["Container"] as? String == (codec == "h264" ? "ts" : "mp4"))
            #expect(video["AudioCodec"] as? String == "aac,ac3,eac3")
            requestedCodecs.mutate { $0.append(codec) }
            return response(
                to: request,
                json: """
                {
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "SupportsDirectPlay": false,
                      "SupportsTranscoding": true,
                      "DefaultSubtitleStreamIndex": \(choice.serverDefault.map(String.init) ?? "null"),
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8"
                    }
                  ]
                }
                """
            )
        }
        defer { URLProtocolStub.handler = nil }

        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).playbackPlan(
            for: playbackItem(),
            subtitleStreamIndex: choice.requested,
            usesServerSubtitlePlaylists: choice.usesServerPlaylists
        )

        #expect(requestedCodecs.value == choice.codecs)
        #expect(plan.needsSubtitleCorrection == choice.isCorrected)
    }

    @Test
    func resolvesTranscodedPlaybackUnderServerBasePath() async throws {
        URLProtocolStub.handler = { request in
            response(
                to: request,
                json: """
                {
                  "PlaySessionId": "session-id",
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "SupportsDirectPlay": false,
                      "SupportsDirectStream": false,
                      "SupportsTranscoding": true,
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8?playSessionId=session-id"
                    }
                  ]
                }
                """
            )
        }
        defer { URLProtocolStub.handler = nil }

        let baseURL = try #require(URL(string: "https://jellyfin.example/media"))
        let client = JellyfinClient(
            session: JellyfinSession(
                serverURL: baseURL,
                accessToken: "token",
                userID: "user-id",
                username: "viewer"
            ),
            urlSession: stubbedURLSession()
        )
        let plan = try await client.playbackPlan(for: playbackItem())

        #expect(plan.playMethod == "Transcode")
        #expect(plan.url.absoluteString == "https://jellyfin.example/media/Videos/movie-id/master.m3u8?playSessionId=session-id")
    }

    @Test(arguments: ["mkv", "mp4"])
    func directStreamUsesThePreparedStream(container: String) async throws {
        stubDirectStream(container: container, transcodingURL: #""/Videos/movie-id/master.m3u8?PlaySessionId=session-id""#)
        defer { URLProtocolStub.handler = nil }

        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession())
            .playbackPlan(for: playbackItem())

        #expect(plan.playMethod == "DirectStream")
        #expect(plan.url.path == "/Videos/movie-id/master.m3u8")
    }

    @Test
    func directStreamFallsBackToTheOriginalOnlyWhenAppleDevicesCanPlayIt() async throws {
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        stubDirectStream(container: "mov,mp4,m4a", transcodingURL: "null")
        let plan = try await client.playbackPlan(for: playbackItem())
        #expect(plan.playMethod == "DirectStream")
        #expect(plan.url.path == "/Videos/movie-id/stream")
        #expect(plan.url.query()?.contains("static=false") == true)
        #expect(plan.url.query()?.contains("mediaSourceId=source-id") == true)

        stubDirectStream(container: "mkv", transcodingURL: "null")
        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.playbackPlan(for: playbackItem())
        }
    }

    private func stubDirectStream(container: String, transcodingURL: String) {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/Items/movie-id/PlaybackInfo")
            return response(
                to: request,
                json: """
                {
                  "PlaySessionId": "session-id",
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "Container": "\(container)",
                      "SupportsDirectPlay": false,
                      "SupportsDirectStream": true,
                      "SupportsTranscoding": true,
                      "TranscodingUrl": \(transcodingURL)
                    }
                  ]
                }
                """
            )
        }
    }

    @Test
    func downloadsTheOriginalFileWhenTheDeviceCanPlayIt() async throws {
        URLProtocolStub.handler = { request in
            if request.url?.path == "/Users/Me" {
                return response(to: request, json: #"{"Policy":{"EnableContentDownloading":true}}"#)
            }
            if request.url?.path == "/Videos/movie-id/source/Subtitles/2/0/Stream.vtt" {
                return response(to: request, json: "WEBVTT")
            }
            #expect(request.url?.path == "/Items/movie-id/PlaybackInfo")
            return response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"mp4","Size":9000,"SupportsDirectPlay":true,"MediaStreams":[
              {"Type":"Subtitle","Index":2,"Language":"eng","IsTextSubtitleStream":true},
              {"Type":"Subtitle","Index":3,"Language":"eng","IsTextSubtitleStream":false}
            ]}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.canDownload())
        let plan = try await client.downloadPlan(for: playbackItem(), maxBitrate: VideoQuality.automatic.downloadBitrate)
        #expect(plan.request.url?.path == "/Videos/movie-id/stream")
        #expect(plan.request.url?.query()?.contains("static=true") == true)
        #expect(plan.expectedBytes == 9_000)
        // Pictures of words can't be saved as text.
        #expect(plan.subtitles.map(\.index) == [2])
        let subtitles = try await client.subtitleData(itemID: "movie-id", mediaSourceID: "source", index: 2)
        #expect(subtitles == Data("WEBVTT".utf8))
        #expect(VideoQuality.saveData.downloadBitrate < VideoQuality.automatic.downloadBitrate)
        #expect(VideoQuality.best.downloadBitrate > VideoQuality.automatic.downloadBitrate)
    }

    @Test
    func estimatesTheSizeOfADownloadTheServerConverts() async throws {
        URLProtocolStub.handler = { request in
            response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"avi","Size":9000,"RunTimeTicks":80000000,"SupportsDirectPlay":false,
              "SupportsTranscoding":true,
              "TranscodingUrl":"/videos/movie-id/stream.mp4?VideoBitrate=900&AudioBitrate=100&TranscodeReasons=VideoCodecNotSupported"}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = try await client.downloadPlan(for: playbackItem(), maxBitrate: 1_000)
        #expect(plan.request.url?.path == "/videos/movie-id/stream.mp4")
        #expect(plan.expectedBytes == 1_000)

        URLProtocolStub.handler = { request in response(to: request, json: #"{"MediaSources":[]}"#) }
        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.downloadPlan(for: playbackItem(), maxBitrate: 1_000)
        }
    }

    @Test
    func aLatePlaceNeverReplacesANewerOne() async throws {
        let paths = LockedValue<[String]>([])
        URLProtocolStub.handler = { request in
            paths.mutate { $0.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")") }
            return request.httpMethod == "GET"
                ? response(to: request, json: #"{"UserData":{"LastPlayedDate":"2026-01-02T10:00:00.1234567Z"}}"#)
                : response(to: request, json: #"{"PlaybackPositionTicks":50,"Played":false}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        func progress(_ day: String, isPlayed: Bool = false) throws -> OfflineProgress {
            OfflineProgress(
                itemID: "movie-id", userID: session().userID, positionTicks: 50, isPlayed: isPlayed,
                date: try Date("\(day)T10:00:00Z", strategy: .iso8601)
            )
        }
        #expect(try await client.send(progress("2026-01-01")) == nil)
        #expect(paths.value == ["GET /Items/movie-id"])

        #expect(try await client.send(progress("2026-01-03"))?.playbackPositionTicks == 50)
        #expect(paths.value.last == "POST /UserItems/movie-id/UserData")
        _ = try await client.send(progress("2026-01-03", isPlayed: true))
        #expect(paths.value.last?.contains("PlayedItems/movie-id") == true)
    }

    @Test
    func rejectsPlaybackInfoErrorAsNoCompatiblePlayback() async {
        URLProtocolStub.handler = { request in
            response(
                to: request,
                json: #"{"ErrorCode":"NoCompatibleStream","MediaSources":[]}"#
            )
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.playbackPlan(for: playbackItem())
        }
    }

    @Test(arguments: [
        (200, "NotAllowed", JellyfinClientError.playbackNotAllowed),
        (200, "RateLimitExceeded", .tooManyVideosPlaying),
        (404, "", .titleMissing)
    ])
    func saysWhyTheLibraryRefusesToPlay(status: Int, code: String, expected: JellyfinClientError) async {
        URLProtocolStub.handler = { request in
            response(to: request, status: status, json: #"{"ErrorCode":"\#(code)","MediaSources":[]}"#)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        await #expect(throws: expected) {
            try await client.playbackPlan(for: playbackItem())
        }
        #expect(UserFacingError.message(for: expected) != UserFacingError.message(for: JellyfinClientError.requestFailed(500)))
    }

    @Test
    func convertsAVideoThatDidNotPlay() async throws {
        let requested = RequestBodies()
        URLProtocolStub.handler = { request in
            requested.record(request)
            return response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"mp4","RunTimeTicks":600000000,"SupportsTranscoding":true,
            "TranscodingUrl":"/master.m3u8?TranscodeReasons=ContainerNotSupported"}]}
            """)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let repackaged = try await client.playbackPlan(for: playbackItem())
        #expect(!repackaged.isConverted)
        #expect(repackaged.duration == 60)
        let converted = try await client.playbackPlan(for: playbackItem(), convertsVideo: true)
        #expect(converted.isConverted)
        let flags = ["EnableDirectPlay", "EnableDirectStream", "AllowVideoStreamCopy", "AllowAudioStreamCopy"]
        #expect(flags.allSatisfy { requested.all.first?[$0] as? Bool == true })
        #expect(flags.allSatisfy { requested.all.last?[$0] as? Bool == false })
    }

    struct LanguageCase {
        var languages = PlaybackLanguages()
        var audio = 1
        var subtitles: Int?
    }

    @Test(arguments: [
        LanguageCase(),
        LanguageCase(languages: PlaybackLanguages(audio: "eng", subtitles: .off)),
        LanguageCase(languages: PlaybackLanguages(audio: "spa"), audio: 2),
        LanguageCase(languages: PlaybackLanguages(subtitles: .language("spa")), subtitles: 5),
        LanguageCase(languages: PlaybackLanguages(audio: "spa", subtitles: .language("eng")), audio: 2, subtitles: 3),
        LanguageCase(languages: PlaybackLanguages(audio: "fra", subtitles: .language("fra")))
    ])
    func startsWithTheLanguagesPickedBefore(expected: LanguageCase) async throws {
        URLProtocolStub.handler = { request in
            let payload = try JSONSerialization.jsonObject(with: #require(request.bodyData())) as? [String: Any]
            let isFollowUp = payload?["AudioStreamIndex"] != nil || payload?["SubtitleStreamIndex"] != nil
            #expect(payload?["MaxStreamingBitrate"] as? Int == VideoQuality.dataSavingBitrate)
            #expect(!isFollowUp || payload?["MediaSourceId"] as? String == "source-id")
            return response(to: request, json: """
            {"PlaySessionId":"play-session","MediaSources":[{
              "Id":"source-id","Container":"mp4","SupportsDirectPlay":false,"SupportsDirectStream":true,
              "SupportsTranscoding":true,"TranscodingUrl":"/videos/movie-id/master.m3u8",
              "DefaultAudioStreamIndex":1,
              "MediaStreams":[
                {"Type":"Audio","Index":1,"Language":"eng","IsDefault":true},
                {"Type":"Audio","Index":2,"Language":"spa"},
                {"Type":"Subtitle","Index":3,"Language":"eng"},
                {"Type":"Subtitle","Index":4,"Language":"spa","IsForced":true},
                {"Type":"Subtitle","Index":5,"Language":"spa"}
              ]
            }]}
            """)
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = try await client.playbackPlan(
            for: playbackItem(),
            languages: expected.languages,
            maxBitrate: VideoQuality.dataSavingBitrate
        )
        #expect(plan.selectedAudioIndex == expected.audio)
        #expect(plan.selectedSubtitleIndex == expected.subtitles)
        #expect(plan.audioTracks.map(\.language) == ["eng", "spa"])
    }

    @Test
    func choosingSubtitlesOffWinsOverTheServersDefault() async throws {
        let source = try JSONDecoder().decode(MediaSourceInfo.self, from: Data("""
        {"Id":"source-id","DefaultSubtitleStreamIndex":3,"MediaStreams":[
          {"Type":"Subtitle","Index":3,"Language":"eng"}
        ]}
        """.utf8))
        #expect(source.subtitleIndex(for: PlaybackLanguages(subtitles: .off)) == -1)
        #expect(source.subtitleIndex(for: PlaybackLanguages(subtitles: .language("eng"))) == nil)
        #expect(source.subtitleIndex(for: PlaybackLanguages()) == nil)
    }

    @Test
    func reportsPlaybackLifecycle() async throws {
        let observedPaths = LockedValue<[String]>([])
        URLProtocolStub.handler = { request in
            let path = request.url?.path ?? ""
            observedPaths.mutate { $0.append(path) }
            #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
            let json = request.bodyData().flatMap {
                try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
            }
            #expect(json?["ItemId"] as? String == "movie-id")
            #expect(json?["MediaSourceId"] as? String == "source-id")
            #expect(json?["PlaySessionId"] as? String == "session-id")
            switch path {
            case "/Sessions/Playing":
                #expect(json?["PositionTicks"] as? Int64 == 0)
                #expect(json?["PlayMethod"] as? String == "DirectPlay")
                #expect((json?["CanSeek"] as? NSNumber)?.boolValue == true)
            case "/Sessions/Playing/Progress":
                #expect((json?["PositionTicks"] as? NSNumber)?.int64Value == 90_000_000)
                #expect((json?["IsPaused"] as? NSNumber)?.boolValue == false)
                #expect((json?["AudioStreamIndex"] as? NSNumber)?.intValue == 2)
                #expect((json?["SubtitleStreamIndex"] as? NSNumber)?.intValue == 4)
            case "/Sessions/Playing/Stopped":
                #expect((json?["PositionTicks"] as? NSNumber)?.int64Value == 90_000_000)
                #expect((json?["Failed"] as? NSNumber)?.boolValue == false)
            default:
                Issue.record("Unexpected playback lifecycle request path: \(path)")
            }
            return response(to: request, status: 204)
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = PlaybackPlan(
            itemID: "movie-id",
            url: serverURL,
            mediaSourceID: "source-id",
            playSessionID: "session-id",
            playMethod: "DirectPlay",
            startTimeTicks: 0,
            selectedAudioIndex: 2,
            selectedSubtitleIndex: 4
        )
        try await client.reportPlaybackStarted(plan)
        try await client.reportPlaybackProgress(
            plan,
            positionTicks: 90_000_000,
            isPaused: false
        )
        try await client.reportPlaybackStopped(plan, positionTicks: 90_000_000)

        #expect(observedPaths.value == [
            "/Sessions/Playing",
            "/Sessions/Playing/Progress",
            "/Sessions/Playing/Stopped"
        ])
    }

    @Test
    func loadsChaptersSegmentsAndTrickplayMetadata() async throws {
        URLProtocolStub.handler = { request in
            switch request.url?.path {
            case "/Items/movie-id":
                return response(
                    to: request,
                    json: """
                    {
                      "Chapters": [
                        {"StartPositionTicks":0,"Name":"Opening"},
                        {"StartPositionTicks":600000000,"Name":"The story"}
                      ],
                      "Trickplay": {
                        "movie-id": {
                          "320": {
                            "Width":320,
                            "Height":180,
                            "TileWidth":10,
                            "TileHeight":10,
                            "ThumbnailCount":150,
                            "Interval":10000
                          }
                        }
                      }
                    }
                    """
                )
            case "/MediaSegments/movie-id":
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"intro","Type":"Intro","StartTicks":0,"EndTicks":600000000}]}"#
                )
            case "/Videos/movie-id/Trickplay/320/0.jpg":
                return response(to: request, json: "")
            default:
                return response(to: request, status: 404)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let context = try await client.playbackContext(for: "movie-id")

        #expect(context.chapters.map(\.name) == ["Opening", "The story"])
        #expect(context.segments.first?.actionTitle == "Skip Intro")
        #expect(context.trickplay?.width == 320)
        #expect(context.trickplay?.tilePosition(for: 35)?.tileIndex == 0)
        #expect(context.trickplay?.tilePosition(for: 1_001)?.tileIndex == 1)
        #expect(try await client.trickplayTile(
            itemID: "movie-id",
            tileIndex: 0,
            width: 320,
            mediaSourceID: "source-id"
        ).isEmpty)
    }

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
    func reportsUnauthorizedTrickplayRequests() async {
        defer { URLProtocolStub.handler = nil }
        URLProtocolStub.handler = { request in
            response(to: request, status: 401)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        await #expect(throws: JellyfinClientError.unauthorized) {
            try await client.trickplayTile(itemID: "item", tileIndex: 0, width: 320, mediaSourceID: nil)
        }
    }

    @Test
    func playbackPreparationIgnoresSupersededResults() {
        var generation = PlaybackPreparationGeneration()
        let first = generation.begin()
        let second = generation.begin()

        #expect(generation.isCurrent(first) == false)
        #expect(generation.isCurrent(second))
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

    private func playbackItem() -> JellyfinItem {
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

    private final class LockedValue<Value>: @unchecked Sendable {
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

    private var itemsJSON: String {
        #"{"Items":[{"Id":"movie-id","Name":"Movie","Type":"Movie","RunTimeTicks":7200000000}],"TotalRecordCount":1}"#
    }
}

@Suite
struct ModelTests {
    @Test
    func identifiesPlayableItems() throws {
        let decoder = JSONDecoder()
        let movie = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"1","Name":"Film","Type":"Movie"}"#.utf8))
        let episode = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"2","Name":"Episode","Type":"Episode"}"#.utf8))
        let series = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"3","Name":"Show","Type":"Series"}"#.utf8))

        #expect(movie.isPlayable)
        #expect(episode.isPlayable)
        #expect(!series.isPlayable)
    }

    @Test
    func formatsDurations() throws {
        let decoder = JSONDecoder()
        let short = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"1","Name":"Short","RunTimeTicks":1500000000}"#.utf8))
        let feature = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"2","Name":"Feature","RunTimeTicks":78000000000}"#.utf8))
        let unknown = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"3","Name":"Unknown"}"#.utf8))

        #expect(short.duration == "2m")
        #expect(feature.duration == "2h 10m")
        #expect(unknown.duration == nil)
    }
}

final class URLProtocolStub: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    nonisolated(unsafe) static var handler: Handler?

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// What the server was asked, in order.
private final class RequestBodies: @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []

    var all: [[String: Any]] { lock.withLock { bodies } }

    func record(_ request: URLRequest) {
        guard let data = request.bodyData(),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        lock.withLock { bodies.append(body) }
    }
}

private struct SubtitleChoice: Sendable {
    var usesServerPlaylists = false
    let requested: Int?
    let serverDefault: Int?
    let codecs: [String]
    var isCorrected = false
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

private extension URL {
    func query() -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.percentEncodedQuery
    }
}

extension URLRequest {
    func bodyData() -> Data? {
        if let httpBody {
            return httpBody
        }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}
