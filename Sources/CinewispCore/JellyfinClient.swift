import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum JellyfinClientError: LocalizedError, Equatable, Sendable {
    case invalidServerURL
    case invalidResponse
    case startupWizardIncomplete
    case unauthorized
    case quickConnectDisabled
    case quickConnectExpired
    case noCompatiblePlayback
    case playbackNotAllowed
    case tooManyVideosPlaying
    /// The library no longer has the title.
    case titleMissing
    case requestFailed(Int)
    case decodingFailed
    /// This device has no connection, or isn't allowed to use the local network.
    case notConnected
    /// The system refuses unencrypted connections beyond the home network.
    case insecureAddress
    /// The server's certificate is out of date, or one that this device doesn't trust.
    case untrustedCertificate
    /// The library's version doesn't answer what this app asks.
    case serverTooOld
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "Enter a valid HTTP or HTTPS server URL."
        case .invalidResponse:
            return "The server returned an invalid response."
        case .startupWizardIncomplete:
            return "The library hasn't finished its first-time setup."
        case .unauthorized:
            return "That sign-in didn't work. Check your username and password, or use Quick Connect."
        case .quickConnectDisabled:
            return "Quick Connect is not enabled on this server."
        case .quickConnectExpired:
            return "The Quick Connect code expired. Generate a new code and try again."
        case .noCompatiblePlayback:
            return "This item could not be prepared for playback. Try again, or choose another version."
        case .playbackNotAllowed:
            return "This account isn't allowed to play this item."
        case .tooManyVideosPlaying:
            return "The server's limit for simultaneous playback was reached."
        case .titleMissing:
            return "The server no longer has this item."
        case .requestFailed(let status):
            return "The server returned an error (HTTP \(status))."
        case .decodingFailed:
            return "The server response could not be read."
        case .notConnected:
            return "This device isn't connected to a network."
        case .insecureAddress:
            return "The server doesn't offer an encrypted connection at this address."
        case .untrustedCertificate:
            return "The server's certificate isn't trusted by this device."
        case .serverTooOld:
            return "The server is older than version \(DiscoveredServer.oldestSupportedVersion)."
        case .transport(let message):
            return message
        }

    }
}

public enum JellyfinURL {
    public static func normalizedServerURL(from value: String) -> URL? {
        var input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !input.contains("://") {
            let hasIPv6Address = input.filter { $0 == ":" }.count > 1
            if hasIPv6Address, !input.hasPrefix("[") {
                input = "http://[\(input)]"
            } else {
                input = "http://\(input)"
            }
        }
        guard var components = URLComponents(string: input),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        components.path = components.path.replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Whether an address only leads somewhere inside one network, such as the Wi-Fi at home.
    public static func isHomeOnly(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host.contains(":") {
            return host == "::1" || ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains { host.hasPrefix($0) }
        }
        let parts = host.split(separator: ".")
        let numbers = parts.compactMap { UInt8($0) }
        if parts.count == 4, numbers.count == 4 {
            switch (numbers[0], numbers[1]) {
            case (10, _), (127, _), (169, 254), (172, 16...31), (192, 168), (100, 64...127): return true
            default: return false
            }
        }
        return parts.count == 1 || ["local", "lan", "home", "internal", "arpa"].contains(parts.last)
    }

    /// Names such as "nas.lan" stay in the home, but the system doesn't know that and wants encryption for them too.
    private static func canBeUnencrypted(_ url: URL) -> Bool {
        let ending = url.host?.lowercased().split(separator: ".").last ?? ""
        return isHomeOnly(url) && !["lan", "home", "internal", "arpa"].contains(ending)
    }

    /// What someone may mean by the address they typed, most likely first.
    ///
    /// Encrypted addresses come first even if someone typed "http" wherever the system refuses all others.
    public static func serverCandidates(from value: String) -> [URL] {
        guard let typed = normalizedServerURL(from: value) else { return [] }
        guard typed.scheme == "http", !canBeUnencrypted(typed) else { return withUsualPort(typed) }
        var encrypted = URLComponents(url: typed, resolvingAgainstBaseURL: false)
        encrypted?.scheme = "https"
        return (encrypted?.url).map(withUsualPort).map { $0 + [typed] } ?? [typed]
    }

    private static func withUsualPort(_ address: URL) -> [URL] {
        guard address.port == nil, address.path.isEmpty else { return [address] }
        let port = address.scheme == "https" ? 8920 : 8096
        return [address, URL(string: "\(address.absoluteString):\(port)")].compactMap { $0 }
    }
}

public final class JellyfinClient: @unchecked Sendable {
    /// Jellyfin 10.12 and later disable the legacy `X-Emby-*` and `X-MediaBrowser-Token`
    /// headers by default, so every request uses the standard `Authorization` header.
    private static let authorizationHeaderName = "Authorization"

    public let session: JellyfinSession
    let urlSession: URLSession
    private let artworkCache: ArtworkCache?
    static let apiURLSession = URLSession(configuration: apiURLSessionConfiguration())
    /// For pictures that nobody is waiting for: one at a time, after everything else, and only without a data allowance.
    private static let preparationURLSession: URLSession = {
        let configuration = apiURLSessionConfiguration()
        configuration.networkServiceType = .background
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.allowsExpensiveNetworkAccess = false
        configuration.allowsConstrainedNetworkAccess = false
        return URLSession(configuration: configuration)
    }()
    private let preparationURLSession: URLSession

    public init(session: JellyfinSession) {
        self.session = session
        urlSession = Self.apiURLSession
        preparationURLSession = Self.preparationURLSession
        artworkCache = .shared
    }

    public init(session: JellyfinSession, urlSession: URLSession, artworkCache: ArtworkCache? = nil) {
        self.session = session
        self.urlSession = urlSession
        preparationURLSession = urlSession
        self.artworkCache = artworkCache
    }

    static func apiURLSessionConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        return configuration
    }

    /// Headers that authorize media requests made outside this client, such as AVPlayer streams.
    public var mediaRequestHeaders: [String: String] {
        [
            Self.authorizationHeaderName: Self.authorizationHeader(
                token: session.accessToken,
                deviceID: Self.stableDeviceID()
            )
        ]
    }

    /// The same address with the sign-in in it, for a TV that loads a video itself. AirPlay doesn't pass on
    /// `mediaRequestHeaders`, and refuses videos that need them.
    public func addressForAnotherScreen(_ url: URL) -> URL {
        guard !url.isFileURL, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        // The server already adds it to the streams it prepares.
        let hasSignIn = components.queryItems?.contains { ["apikey", "api_key"].contains($0.name.lowercased()) } == true
        guard !hasSignIn else { return url }
        let query = components.percentEncodedQuery.map { "\($0)&" } ?? ""
        components.percentEncodedQuery = "\(query)ApiKey=\(Self.queryValue(session.accessToken))"
        return components.url ?? url
    }

    private static func queryValue(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }

    public static func signIn(
        serverURL: URL,
        username: String,
        password: String,
        deviceID: String,
        urlSession: URLSession? = nil
    ) async throws -> JellyfinSession {
        let urlSession = urlSession ?? apiURLSession
        var request = URLRequest(url: serverURL.appendingPathComponent("Users/AuthenticateByName"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authorizationHeader(token: nil, deviceID: deviceID), forHTTPHeaderField: Self.authorizationHeaderName)
        request.httpBody = try JSONEncoder().encode(
            ["Username": username, "Pw": password]
        )

        let response: AuthenticationResult
        do {
            response = try await perform(request, with: urlSession)
        } catch JellyfinClientError.requestFailed(400) {
            throw JellyfinClientError.unauthorized
        }
        return JellyfinSession(
            serverURL: serverURL,
            accessToken: response.accessToken,
            userID: response.user.id,
            username: response.user.name
        )
    }

    public static func validateServer(
        at serverURL: URL,
        timeout: TimeInterval? = nil,
        urlSession: URLSession? = nil
    ) async throws -> DiscoveredServer {
        let urlSession = urlSession ?? apiURLSession
        var request = URLRequest(url: serverURL.appendingPathComponent("System/Info/Public"))
        if let timeout {
            request.timeoutInterval = timeout
        }
        let info: PublicSystemInfo = try await perform(request, with: urlSession)
        if info.startupWizardCompleted == false {
            throw JellyfinClientError.startupWizardIncomplete
        }
        guard let id = info.id,
              !id.isEmpty,
              let name = info.serverName,
              !name.isEmpty else {
            throw JellyfinClientError.invalidResponse
        }
        return DiscoveredServer(
            id: id,
            name: name,
            address: serverURL,
            version: info.version
        )
    }

    public static func isQuickConnectEnabled(
        at serverURL: URL,
        deviceID: String,
        urlSession: URLSession? = nil
    ) async throws -> Bool {
        let urlSession = urlSession ?? apiURLSession
        var request = URLRequest(url: serverURL.appendingPathComponent("QuickConnect/Enabled"))
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        return try await perform(request, with: urlSession)
    }

    public static func beginQuickConnect(
        at serverURL: URL,
        deviceID: String,
        urlSession: URLSession? = nil
    ) async throws -> QuickConnectRequest {
        let urlSession = urlSession ?? apiURLSession
        var request = URLRequest(url: serverURL.appendingPathComponent("QuickConnect/Initiate"))
        request.httpMethod = "POST"
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        do {
            let result: QuickConnectResult = try await perform(request, with: urlSession)
            return QuickConnectRequest(code: result.code, secret: result.secret)
        } catch JellyfinClientError.unauthorized {
            throw JellyfinClientError.quickConnectDisabled
        }
    }

    public static func quickConnectIsAuthorized(
        at serverURL: URL,
        secret: String,
        deviceID: String,
        urlSession: URLSession? = nil
    ) async throws -> Bool {
        let urlSession = urlSession ?? apiURLSession
        guard var components = URLComponents(
            url: serverURL.appendingPathComponent("QuickConnect/Connect"),
            resolvingAgainstBaseURL: false
        ) else {
            throw JellyfinClientError.invalidServerURL
        }
        components.queryItems = [URLQueryItem(name: "secret", value: secret)]
        guard let url = components.url else {
            throw JellyfinClientError.invalidServerURL
        }
        var request = URLRequest(url: url)
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        do {
            let result: QuickConnectResult = try await perform(request, with: urlSession)
            return result.authenticated
        } catch JellyfinClientError.requestFailed(404) {
            throw JellyfinClientError.quickConnectExpired
        }
    }

    public static func finishQuickConnect(
        at serverURL: URL,
        secret: String,
        deviceID: String,
        urlSession: URLSession? = nil
    ) async throws -> JellyfinSession {
        let urlSession = urlSession ?? apiURLSession
        var request = URLRequest(
            url: serverURL.appendingPathComponent("Users/AuthenticateWithQuickConnect")
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        request.httpBody = try JSONEncoder().encode(["Secret": secret])
        let response: AuthenticationResult = try await perform(request, with: urlSession)
        return JellyfinSession(
            serverURL: serverURL,
            accessToken: response.accessToken,
            userID: response.user.id,
            username: response.user.name
        )
    }

    /// Ends this session on the server so its saved sign-in can't be used again.
    public func signOut() async throws {
        var request = authenticatedRequest(path: "Sessions/Logout", query: [:])
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }

    /// Fails with `unauthorized` only when the server no longer accepts this sign-in.
    public func checkSignIn() async throws {
        try await Self.performRequest(authenticatedRequest(path: "Users/Me", query: [:]), with: urlSession)
    }

    public func libraries() async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "UserViews",
            query: ["userId": session.userID, "includeExternalContent": "false"]
        )
        // The app has nothing to show for live TV and books, and playlists have their own place in My Lists.
        return result.items.filter { !["livetv", "books", "playlists"].contains($0.collectionType ?? "") }
    }

    public func resumeItems(limit: Int = 20) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "UserItems/Resume",
            query: [
                "userId": session.userID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags,SeriesName,ParentIndexNumber,IndexNumber",
                "enableUserData": "true",
                "mediaTypes": "Video"
            ]
        )
        return result.items
    }

    public func nextUpItems(limit: Int = 20) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "Shows/NextUp",
            query: [
                "userId": session.userID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags,SeriesName,ParentIndexNumber,IndexNumber",
                "enableUserData": "true",
                "enableImages": "true",
                "enableResumable": "true",
                "enableRewatching": "false"
            ]
        )
        return result.items
    }

    /// The episode of a show that someone should watch next: where they stopped, or else the first one.
    public func episodeToPlay(in series: JellyfinItem, seasons: [JellyfinItem]) async throws -> JellyfinItem? {
        let next: ItemsResponse = try await request(
            path: "Shows/NextUp",
            query: [
                "userId": session.userID,
                "seriesId": series.id,
                "limit": "1",
                "fields": "Overview",
                "enableUserData": "true",
                "enableResumable": "true"
            ]
        )
        if let episode = next.items.first { return episode }
        // Specials aren't where a show begins.
        guard let season = seasons.first(where: { $0.indexNumber != 0 }) ?? seasons.first else { return nil }
        let first: ItemsResponse = try await request(
            path: "Shows/\(series.id)/Episodes",
            query: ["userId": session.userID, "seasonId": season.id, "limit": "1", "enableUserData": "true"]
        )
        return first.items.first
    }

    /// What's new in one library. Several new episodes of a show appear as the show.
    public func latestItems(in libraryID: String, limit: Int = 18) async throws -> [JellyfinItem] {
        try await request(
            path: "Items/Latest",
            query: [
                "userId": session.userID,
                "parentId": libraryID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags,SeriesName,ParentIndexNumber,IndexNumber",
                "enableUserData": "true",
                "groupItems": "true"
            ]
        )
    }

    public func featuredCollections(limit: Int = 12) async throws -> [JellyfinItem] {
        var filters = LibraryFilters.defaults
        filters.collectionsOnly = true
        filters.sort = .name
        return try await itemPage(filters: filters, limit: limit).items
    }

    public func nextEpisode(after item: JellyfinItem) async throws -> JellyfinItem? {
        guard item.type == "Episode" else { return nil }
        if let seriesID = item.seriesID {
            // Next Up can still list the episode being watched, so ask for the series order instead.
            let result: ItemsResponse = try await request(
                path: "Shows/\(seriesID)/Episodes",
                query: [
                    "userId": session.userID,
                    "startItemId": item.id,
                    "limit": "2",
                    "isMissing": "false",
                    "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags",
                    "enableUserData": "true"
                ]
            )
            return result.items.first { $0.id != item.id }
        }
        guard let seriesName = item.seriesName else { return nil }
        let candidates = try await nextUpItems(limit: 40)
        return candidates.first { $0.seriesName == seriesName && $0.id != item.id }
    }

    public func playlists(limit: Int = 1_000) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "Items",
            query: [
                "userId": session.userID,
                "includeItemTypes": "Playlist",
                "recursive": "true",
                "sortBy": "SortName",
                "sortOrder": "Ascending",
                "limit": String(limit),
                "fields": "Overview,ImageTags",
                "enableUserData": "true"
            ]
        )
        return result.items
    }

    public func playlistItems(_ playlistID: String) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "Playlists/\(playlistID)/Items",
            query: [
                "userId": session.userID,
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags",
                "enableImages": "true",
                "enableUserData": "true"
            ]
        )
        return result.items
    }

    public func createPlaylist(name: String, itemIDs: [String] = []) async throws -> String {
        let result: PlaylistCreationResult = try await mutation(
            path: "Playlists",
            body: CreatePlaylistRequest(
                name: name,
                ids: itemIDs,
                userID: session.userID,
                mediaType: nil
            )
        )
        return result.id
    }

    public func renamePlaylist(_ playlistID: String, name: String) async throws {
        try await performMutation(
            path: "Playlists/\(playlistID)",
            body: UpdatePlaylistRequest(name: name)
        )
    }

    public func deletePlaylist(_ playlistID: String) async throws {
        try await delete(path: "Items/\(playlistID)")
    }

    func delete(path: String) async throws {
        var request = authenticatedRequest(path: path, query: [:])
        request.httpMethod = "DELETE"
        try await Self.performRequest(request, with: urlSession)
    }

    public func add(_ itemIDs: [String], toPlaylist playlistID: String) async throws {
        guard !itemIDs.isEmpty else { return }
        var request = authenticatedRequest(
            path: "Playlists/\(playlistID)/Items",
            query: [
                "ids": itemIDs.joined(separator: ","),
                "userId": session.userID
            ]
        )
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }

    public func remove(_ entryIDs: [String], fromPlaylist playlistID: String) async throws {
        guard !entryIDs.isEmpty else { return }
        var request = authenticatedRequest(
            path: "Playlists/\(playlistID)/Items",
            query: ["entryIds": entryIDs.joined(separator: ",")]
        )
        request.httpMethod = "DELETE"
        try await Self.performRequest(request, with: urlSession)
    }

    public func movePlaylistEntry(
        _ entryID: String,
        in playlistID: String,
        to index: Int
    ) async throws {
        var request = authenticatedRequest(
            path: "Playlists/\(playlistID)/Items/\(entryID)/Move/\(index)",
            query: [:]
        )
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }

    public func itemPage(
        parentID: String? = nil,
        personID: String? = nil,
        searchTerm: String? = nil,
        itemTypes: [String] = [],
        filters: LibraryFilters = .defaults,
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize
    ) async throws -> ItemsResponse {
        var query = [
            "userId": session.userID,
            "startIndex": String(startIndex),
            "limit": String(limit),
            // Names settle ties, so items keep their order from one page to the next.
            "sortBy": filters.sort == .name ? filters.sort.rawValue : "\(filters.sort.rawValue),SortName",
            "sortOrder": filters.sort.order,
            "recursive": "false",
            "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags"
        ]
        if let parentID {
            query["parentId"] = parentID
        }
        if let searchTerm, !searchTerm.isEmpty {
            query["searchTerm"] = searchTerm
            query["recursive"] = "true"
        }
        if let personID {
            query["personIds"] = personID
            query["recursive"] = "true"
        }
        var itemTypes = itemTypes
        if parentID == nil, filters.genre != nil || filters.studio != nil {
            // Without a library to look in, the server would otherwise only look at the libraries themselves.
            query["recursive"] = "true"
            itemTypes = itemTypes.isEmpty ? Self.titleTypes : itemTypes
        }
        if !itemTypes.isEmpty {
            query["includeItemTypes"] = itemTypes.joined(separator: ",")
        }
        Self.apply(filters, to: &query)
        return try await request(path: "Items", query: query)
    }

    private static func apply(_ filters: LibraryFilters, to query: inout [String: String]) {
        if let genre = filters.genre {
            query["genres"] = genre
        }
        if let studio = filters.studio {
            query["studios"] = studio
        }
        if let year = filters.year {
            query["years"] = String(year)
        }
        switch filters.watch {
        case .any:
            break
        case .watched:
            query["isPlayed"] = "true"
        case .unwatched:
            query["isPlayed"] = "false"
        }
        if filters.favoritesOnly {
            query["isFavorite"] = "true"
        }
        if filters.collectionsOnly {
            query["includeItemTypes"] = "BoxSet"
            query["recursive"] = "true"
        }
    }

    public func musicArtistPage(
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize
    ) async throws -> ItemsResponse {
        try await request(
            path: "Artists",
            query: [
                "userId": session.userID,
                "startIndex": String(startIndex),
                "limit": String(limit),
                "sortBy": "SortName",
                "sortOrder": "Ascending"
            ]
        )
    }

    public func musicAlbumPage(
        artistID: String? = nil,
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize
    ) async throws -> ItemsResponse {
        var query = [
            "startIndex": String(startIndex),
            "limit": String(limit),
            "userId": session.userID,
            "includeItemTypes": "MusicAlbum",
            "recursive": "true",
            "sortBy": "SortName",
            "sortOrder": "Ascending"
        ]
        if let artistID {
            query["artistIds"] = artistID
        }
        return try await request(path: "Items", query: query)
    }

    public func musicSongPage(
        albumID: String? = nil,
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize,
        isRandom: Bool = false
    ) async throws -> ItemsResponse {
        let order = albumID == nil ? "SortName" : "ParentIndexNumber,IndexNumber,SortName"
        var query = [
            "startIndex": String(startIndex),
            "limit": String(limit),
            "userId": session.userID,
            "includeItemTypes": "Audio",
            "recursive": "true",
            "sortBy": isRandom ? "Random" : order,
            "sortOrder": "Ascending"
        ]
        if let albumID {
            query["parentId"] = albumID
        }
        return try await request(path: "Items", query: query)
    }

    private static let titleTypes = ["Movie", "Series"]

    /// The kinds of movies and shows in every library.
    public func genres() async throws -> [String] {
        let response: ItemsResponse = try await request(path: "Genres", query: [
            "userId": session.userID,
            "includeItemTypes": Self.titleTypes.joined(separator: ","),
            "sortBy": "SortName",
            "sortOrder": "Ascending",
            "enableImages": "false"
        ])
        return response.items.map(\.name)
    }

    public func filterOptions(parentID: String?) async throws -> LibraryFilterOptions {
        var genreQuery = [
            "userId": session.userID,
            "limit": "100",
            "sortBy": "SortName",
            "sortOrder": "Ascending",
            "enableImages": "false"
        ]
        var studioQuery = genreQuery
        var yearQuery = [
            "limit": "100",
            "sortOrder": "Descending"
        ]
        if let parentID {
            genreQuery["parentId"] = parentID
            studioQuery["parentId"] = parentID
            yearQuery["parentId"] = parentID
        }
        async let genreResponse: ItemsResponse = request(
            path: "Genres",
            query: genreQuery
        )
        async let studioResponse: ItemsResponse = request(
            path: "Studios",
            query: studioQuery
        )
        async let yearResponse: ItemsResponse = request(
            path: "Years",
            query: yearQuery
        )
        let genres = try await genreResponse.items.map(\.name)
        let studios = try await studioResponse.items.map(\.name)
        let years = try await yearResponse.items.compactMap { Int($0.name) }
        return LibraryFilterOptions(genres: genres, studios: studios, years: years)
    }

    /// Where someone stopped, on whichever device they watched last.
    public func position(of itemID: String) async throws -> Int64? {
        let userData: UserData = try await request(path: "UserItems/\(itemID)/UserData", query: ["userId": session.userID])
        return userData.playbackPositionTicks
    }

    public func accountLanguages() async throws -> AccountLanguages {
        try await request(path: "Users/Me", query: [:])
    }

    public func item(id: String) async throws -> JellyfinItem {
        try await request(
            path: "Items/\(id)",
            query: [
                "userId": session.userID,
                "fields": "Overview,Genres,Studios,People,ProductionYear"
            ]
        )
    }

    public func similarItems(to itemID: String, limit: Int = 12) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "Items/\(itemID)/Similar",
            query: [
                "userId": session.userID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags"
            ]
        )
        return result.items
    }

    /// Videos that come with a title, trailers first. Few titles have any, and a page is complete without them,
    /// so a problem here only leaves them out.
    public func extras(for itemID: String) async -> [JellyfinItem] {
        async let trailers = videos(at: "Items/\(itemID)/LocalTrailers")
        async let features = videos(at: "Items/\(itemID)/SpecialFeatures")
        let found = await trailers + features
        // Music for menus and test clips aren't for watching.
        return found.filter { $0.isPlayable && !["ThemeSong", "ThemeVideo", "Sample"].contains($0.extraType) }
    }

    private func videos(at path: String) async -> [JellyfinItem] {
        do {
            return try await request(path: path, query: ["userId": session.userID])
        } catch {
            Diagnostics.record("Loading extras", in: .network, error: error)
            return []
        }
    }

    public func seasons(for seriesID: String) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "Shows/\(seriesID)/Seasons",
            query: [
                "userId": session.userID,
                "enableUserData": "true",
                "fields": "Overview,ProductionYear,ImageTags"
            ]
        )
        return result.items
    }

    public func setPlayed(_ isPlayed: Bool, for itemID: String) async throws -> UserData {
        try await updateUserState(
            path: "UserPlayedItems/\(itemID)",
            method: isPlayed ? "POST" : "DELETE"
        )
    }

    public func setFavorite(_ isFavorite: Bool, for itemID: String) async throws -> UserData {
        try await updateUserState(
            path: "UserFavoriteItems/\(itemID)",
            method: isFavorite ? "POST" : "DELETE"
        )
    }

    /// Clears where playback stopped, which takes the item out of Continue Watching on every device.
    /// The server has no other way to hide it.
    public func forgetPosition(of itemID: String) async throws -> UserData {
        try await mutation(
            path: "UserItems/\(itemID)/UserData",
            query: ["userId": session.userID],
            body: PositionUpdate(positionTicks: 0)
        )
    }

    private func updateUserState(path: String, method: String) async throws -> UserData {
        var request = authenticatedRequest(path: path, query: ["userId": session.userID])
        request.httpMethod = method
        return try await Self.perform(request, with: urlSession)
    }

    /// - Parameters:
    ///   - mediaSourceID: The copy that's already playing, to ask only about that one.
    ///   - preferredCopyID: The copy someone picked. If the library no longer has it, another one plays.
    ///   - languages: What someone picked in the app, which always wins.
    ///   - expectedLanguages: What to start with otherwise. Without these, the library decides.
    ///   - usesServerSubtitlePlaylists: Whether subtitles must work without `SubtitlePlaylist`, such as over
    ///     AirPlay. The server then has to convert more videos.
    ///   - convertsVideo: Whether to make a new picture and sound even if the original should play, because it didn't.
    public func playbackPlan(
        for item: JellyfinItem,
        startTimeTicks: Int64? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        mediaSourceID: String? = nil,
        preferredCopyID: String? = nil,
        languages: PlaybackLanguages = PlaybackLanguages(),
        expectedLanguages: ExpectedLanguages? = nil,
        maxBitrate: Int = VideoQuality.unlimitedBitrate,
        usesServerSubtitlePlaylists: Bool = false,
        convertsVideo: Bool = false
    ) async throws -> PlaybackPlan {
        var requestBody = PlaybackInfoRequest(
            userID: session.userID,
            mediaSourceID: mediaSourceID,
            startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0,
            maxStreamingBitrate: maxBitrate,
            maxAudioChannels: 8,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            deviceProfile: DeviceProfile(
                usesServerSubtitlePlaylists: usesServerSubtitlePlaylists && (subtitleStreamIndex ?? -1) >= 0
            )
        )
        if convertsVideo {
            requestBody.enableDirectPlay = false
            requestBody.enableDirectStream = false
            requestBody.allowVideoStreamCopy = false
            requestBody.allowAudioStreamCopy = false
        }
        var response = try await playbackInfo(for: item.id, body: requestBody)
        if response.mediaSources.count > 1,
           let source = response.source(for: item.id, preferredID: preferredCopyID) {
            response.mediaSources = [source]
            requestBody.mediaSourceID = source.id
        }
        if let source = response.mediaSources.first {
            let audioIndex = audioStreamIndex == nil ? source.audioIndex(for: languages, orElse: expectedLanguages) : nil
            let subtitleIndex = subtitleStreamIndex == nil ? source.subtitleIndex(
                for: languages, orElse: expectedLanguages, audioIndex: audioStreamIndex ?? audioIndex
            ) : nil
            if audioIndex != nil || subtitleIndex != nil {
                return try await playbackPlan(
                    for: item,
                    startTimeTicks: startTimeTicks,
                    audioStreamIndex: audioStreamIndex ?? audioIndex,
                    subtitleStreamIndex: subtitleStreamIndex ?? subtitleIndex,
                    mediaSourceID: source.id,
                    maxBitrate: maxBitrate,
                    usesServerSubtitlePlaylists: usesServerSubtitlePlaylists,
                    convertsVideo: convertsVideo
                )
            }
        }
        if let source = response.mediaSources.first,
           source.supportsDirectPlay == true,
           let audioIndex = source.audioIndexUnavailableInDirectPlay(requested: audioStreamIndex) {
            // The original file always starts with its own default audio, so ask the server to
            // prepare a stream containing the chosen track instead.
            requestBody.mediaSourceID = source.id
            requestBody.audioStreamIndex = audioIndex
            requestBody.enableDirectPlay = false
            response = try await playbackInfo(for: item.id, body: requestBody)
        }
        if usesServerSubtitlePlaylists, subtitleStreamIndex == nil,
           response.mediaSources.first?.streamsSubtitles(requested: nil) == true {
            // The server turned on default subtitles, so ask for a stream that keeps them in time.
            requestBody.deviceProfile = DeviceProfile(usesServerSubtitlePlaylists: true)
            response = try await playbackInfo(for: item.id, body: requestBody)
        }

        for source in response.mediaSources {
            if source.supportsDirectPlay == true,
               let url = directPlayURL(
                   itemID: item.id,
                   isAudio: item.type == "Audio",
                   source: source,
                   playSessionID: response.playSessionId,
                   startTimeTicks: requestBody.startTimeTicks
               ) {
                return playbackPlan(
                    itemID: item.id,
                    url: url,
                    source: source,
                    playMethod: "DirectPlay",
                    context: PlaybackPlanContext(
                        playSessionID: response.playSessionId,
                        startTimeTicks: requestBody.startTimeTicks,
                        audioIndex: requestBody.audioStreamIndex,
                        subtitleIndex: subtitleStreamIndex
                    )
                )
            }
            // Prefer the stream the server prepared: the original container may not play on Apple devices.
            let isDirectStream = source.supportsDirectStream == true
            let preparedURL = isDirectStream || source.supportsTranscoding == true
                ? source.transcodingUrl.flatMap(resolvedMediaURL)
                : nil
            let originalURL = isDirectStream && source.isAppleContainer
                ? directPlayURL(
                    itemID: item.id,
                    isAudio: item.type == "Audio",
                    source: source,
                    playSessionID: response.playSessionId,
                    startTimeTicks: requestBody.startTimeTicks,
                    static: false
                )
                : nil
            if let url = preparedURL ?? originalURL {
                return playbackPlan(
                    itemID: item.id,
                    url: url,
                    source: source,
                    playMethod: isDirectStream ? "DirectStream" : "Transcode",
                    context: PlaybackPlanContext(
                        playSessionID: response.playSessionId,
                        startTimeTicks: requestBody.startTimeTicks,
                        audioIndex: requestBody.audioStreamIndex,
                        subtitleIndex: subtitleStreamIndex,
                        needsSubtitleCorrection: !usesServerSubtitlePlaylists && preparedURL != nil
                            && source.streamsSubtitles(requested: subtitleStreamIndex),
                        isConverted: preparedURL != nil && (convertsVideo || source.needsVideoConversion)
                    )
                )
            }
        }
        throw JellyfinClientError.noCompatiblePlayback
    }

    func playbackInfo(
        for itemID: String,
        body: PlaybackInfoRequest
    ) async throws -> PlaybackInfoResponse {
        let response: PlaybackInfoResponse
        do {
            response = try await mutation(path: "Items/\(itemID)/PlaybackInfo", body: body)
        } catch JellyfinClientError.requestFailed(404) {
            throw JellyfinClientError.titleMissing
        }
        switch response.errorCode {
        case nil:
            return response
        case "NotAllowed":
            throw JellyfinClientError.playbackNotAllowed
        case "RateLimitExceeded":
            throw JellyfinClientError.tooManyVideosPlaying
        default:
            throw JellyfinClientError.noCompatiblePlayback
        }
    }

    /// Tells the server that the device showing this code belongs to the person who's signed in here.
    func approval(code: String) async throws -> Bool {
        var request = authenticatedRequest(path: "QuickConnect/Authorize", query: ["code": code])
        request.httpMethod = "POST"
        return try await Self.perform(request, with: urlSession)
    }

    // MARK: Finding subtitles

    /// Whether this person may add subtitles to the library.
    public func canAddSubtitles() async throws -> Bool {
        let user: UserPermissions = try await request(path: "Users/Me", query: [:])
        return user.canAddSubtitles
    }

    /// - Parameter language: A three-letter code.
    /// - Returns: The most promising subtitles first.
    public func subtitleMatches(for itemID: String, language: String) async throws -> [SubtitleMatch] {
        let matches: [SubtitleMatch] = try await request(
            path: "Items/\(itemID)/RemoteSearch/Subtitles/\(language)",
            query: [:]
        )
        return SubtitleMatch.ranked(matches)
    }

    /// The server saves the subtitles next to the video, for everyone. They appear a few seconds later.
    public func addSubtitles(_ match: SubtitleMatch, to itemID: String) async throws {
        var request = authenticatedRequest(path: "Items/\(itemID)/RemoteSearch/Subtitles/\(match.id)", query: [:])
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }

    /// The tracks as they are now. Adding subtitles changes the numbers of the others.
    public func tracks(of itemID: String) async throws -> MediaTracks {
        let item: MediaStreamsResponse = try await request(path: "Items/\(itemID)", query: ["fields": "MediaStreams"])
        return MediaTracks(
            audio: item.mediaStreams.filter { $0.type == "Audio" }.map(playbackTrack),
            subtitles: item.mediaStreams.filter { $0.type == "Subtitle" }.map(playbackTrack)
        )
    }

    public func playbackContext(for itemID: String) async throws -> PlaybackContext {
        let metadata: PlaybackMetadataResponse = try await request(
            path: "Items/\(itemID)",
            query: ["fields": "Chapters,Trickplay"]
        )
        let segmentResult: MediaSegmentResult? = try? await request(
            path: "MediaSegments/\(itemID)",
            query: [:]
        )
        let chapters = (metadata.chapters ?? []).enumerated().map { index, chapter in
            PlaybackChapter(
                id: index,
                name: chapter.name ?? "Chapter \(index + 1)",
                startTicks: chapter.startPositionTicks
            )
        }
        let segments = (segmentResult?.items ?? []).map {
            PlaybackSegment(
                id: $0.id,
                type: $0.type,
                startTicks: $0.startTicks,
                endTicks: $0.endTicks
            )
        }
        // The server groups these by video file, then by picture width.
        let sizes = metadata.trickplay?[itemID] ?? metadata.trickplay?.min { $0.key < $1.key }?.value
        let trickplay = sizes?
            .compactMap { width, info -> TrickplaySpec? in
                guard let width = Int(width), let info else { return nil }
                return TrickplaySpec(
                    width: width,
                    thumbnailWidth: info.width,
                    thumbnailHeight: info.height,
                    tileWidth: info.tileWidth,
                    tileHeight: info.tileHeight,
                    thumbnailCount: info.thumbnailCount,
                    intervalMilliseconds: info.interval
                )
            }
            .min { abs($0.width - 320) < abs($1.width - 320) }
        return PlaybackContext(
            chapters: chapters,
            segments: segments,
            trickplay: trickplay
        )
    }

    public func trickplayTile(
        itemID: String,
        tileIndex: Int,
        width: Int,
        mediaSourceID: String?
    ) async throws -> Data {
        let request = authenticatedRequest(
            path: "Videos/\(itemID)/Trickplay/\(width)/\(tileIndex).jpg",
            query: mediaSourceID.map { ["mediaSourceId": $0] } ?? [:]
        )
        return try await Self.validatedData(for: request, with: urlSession)
    }

    public func reportPlaybackStarted(_ plan: PlaybackPlan) async throws {
        try await reportPlayback(
            path: "Sessions/Playing",
            plan: plan,
            positionTicks: plan.startTimeTicks,
            isPaused: false
        )
    }

    public func reportPlaybackProgress(
        _ plan: PlaybackPlan,
        positionTicks: Int64,
        isPaused: Bool
    ) async throws {
        try await reportPlayback(
            path: "Sessions/Playing/Progress",
            plan: plan,
            positionTicks: positionTicks,
            isPaused: isPaused
        )
    }

    public func reportPlaybackStopped(
        _ plan: PlaybackPlan,
        positionTicks: Int64,
        failed: Bool = false
    ) async throws {
        var request = authenticatedRequest(path: "Sessions/Playing/Stopped", query: [:])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PlaybackStopRequest(
            itemID: plan.itemID,
            mediaSourceID: plan.mediaSourceID,
            playSessionID: plan.playSessionID,
            positionTicks: positionTicks,
            failed: failed
        ))
        try await Self.performRequest(request, with: urlSession)
    }

    public func imageURL(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) -> URL? {
        var components = URLComponents(
            url: session.address.appendingPathComponent("Items/\(item.id)/Images/\(type)"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "90")
        ]
        return components?.url
    }

    public func imageRequest(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) -> URLRequest? {
        guard let url = imageURL(for: item, type: type, maxWidth: maxWidth) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue(
            Self.authorizationHeader(token: session.accessToken, deviceID: Self.stableDeviceID()),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        return request
    }

    public func imageData(
        for item: JellyfinItem,
        type: String = "Primary",
        maxWidth: Int = 600
    ) async throws -> Data {
        guard let request = imageRequest(for: item, type: type, maxWidth: maxWidth) else {
            throw JellyfinClientError.invalidServerURL
        }
        guard let artworkCache, let key = Self.artworkKey(for: item, type: type, maxWidth: maxWidth) else {
            return try await Self.validatedData(for: request, with: urlSession)
        }
        return try await artworkCache.data(
            for: key,
            profileID: SavedProfile.identifier(for: session)
        ) { [urlSession] in
            try await Self.validatedData(for: request, with: urlSession)
        }
    }

    /// The server gives a picture a new tag when it changes. Without one, a saved copy could be outdated.
    private static func artworkKey(for item: JellyfinItem, type: String, maxWidth: Int) -> String? {
        let tag = type == "Backdrop" ? item.backdropImageTags?.first : item.imageTags?[type]
        return tag.map { "\(item.id)|\(type)|\(maxWidth)|\($0)" }
    }

    /// Saves artwork before it's needed, so it can appear at once. Asks for nothing when it's already saved.
    /// - Parameter type: As for `artworkData`, or "Logo" for the drawn name.
    public func prepareArtwork(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) async throws {
        let source = type == "Logo" ? item.logoSource.map { ($0, type) } : Self.artwork(of: item, type: type)
        guard let (item, type) = source,
              let artworkCache,
              let key = Self.artworkKey(for: item, type: type, maxWidth: maxWidth),
              let request = imageRequest(for: item, type: type, maxWidth: maxWidth) else { return }
        try await artworkCache.prepare(key, profileID: SavedProfile.identifier(for: session)) { [preparationURLSession] in
            try await Self.validatedData(for: request, with: preparationURLSession)
        }
    }

    private static func artwork(of item: JellyfinItem, type: String) -> (item: JellyfinItem, type: String) {
        switch type {
        case "Wide": item.wideArtwork
        case "Backdrop": item.sceneArtwork
        default: (item.artworkSource, type)
        }
    }

    /// Loads an item's artwork: the album cover for songs, and the main picture for items without wide artwork.
    /// "Wide" chooses the best wide picture available, and "Backdrop" the best scene without a title.
    public func artworkData(
        for item: JellyfinItem,
        type: String = "Primary",
        maxWidth: Int = 600
    ) async throws -> Data {
        let (item, type) = Self.artwork(of: item, type: type)
        do {
            return try await imageData(for: item, type: type, maxWidth: maxWidth)
        } catch JellyfinClientError.requestFailed(404) where type != "Primary" {
            return try await imageData(for: item, maxWidth: maxWidth)
        }
    }

    /// The name of a movie or show, drawn the way it is on its poster.
    /// - Returns: `nil` when there isn't one.
    public func logoData(for item: JellyfinItem, maxWidth: Int = 800) async throws -> Data? {
        guard let source = item.logoSource else { return nil }
        return try await imageData(for: source, type: "Logo", maxWidth: maxWidth)
    }

    /// The picture someone chose for their profile.
    ///
    /// Servers show these before anyone signs in. Asking without the saved sign-in keeps it from another server that
    /// happens to have the same address on this network.
    public func profilePictureData() async throws -> Data {
        var request = authenticatedRequest(path: "UserImage", query: ["userId": session.userID])
        request.setValue(nil, forHTTPHeaderField: Self.authorizationHeaderName)
        return try await Self.validatedData(
            for: request,
            with: urlSession
        )
    }

    func request<T: Decodable>(path: String, query: [String: String]) async throws -> T {
        try await Self.perform(authenticatedRequest(path: path, query: query), with: urlSession)
    }

    func mutation<T: Decodable, Body: Encodable>(
        path: String,
        query: [String: String] = [:],
        body: Body
    ) async throws -> T {
        var request = authenticatedRequest(path: path, query: query)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await Self.perform(request, with: urlSession)
    }

    func performMutation<Body: Encodable>(path: String, query: [String: String] = [:], body: Body) async throws {
        var request = authenticatedRequest(path: path, query: query)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        try await Self.performRequest(request, with: urlSession)
    }

    func upload(_ data: Data, as contentType: String, path: String, query: [String: String]) async throws {
        var request = authenticatedRequest(path: path, query: query)
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        try await Self.performRequest(request, with: urlSession)
    }

    func authenticatedRequest(path: String, query: [String: String]) -> URLRequest {
        var components = URLComponents(
            url: session.address.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = query.map(URLQueryItem.init)
        // Servers read a plus sign as a space, as in "Disney+".
        let encodedQuery = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encodedQuery
        guard let url = components?.url else {
            preconditionFailure("A validated Jellyfin session must contain a valid server URL.")
        }
        var request = URLRequest(url: url)
        request.setValue(
            Self.authorizationHeader(token: session.accessToken, deviceID: Self.stableDeviceID()),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        return request
    }

    private func reportPlayback(
        path: String,
        plan: PlaybackPlan,
        positionTicks: Int64,
        isPaused: Bool
    ) async throws {
        var request = authenticatedRequest(path: path, query: [:])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PlaybackStateInfo(
            itemID: plan.itemID,
            mediaSourceID: plan.mediaSourceID,
            playSessionID: plan.playSessionID,
            playMethod: plan.playMethod,
            positionTicks: positionTicks,
            isPaused: isPaused,
            audioStreamIndex: plan.selectedAudioIndex,
            subtitleStreamIndex: plan.selectedSubtitleIndex
        ))
        try await Self.performRequest(request, with: urlSession)
    }

    func directPlayURL(
        itemID: String,
        isAudio: Bool,
        source: MediaSourceInfo,
        playSessionID: String?,
        startTimeTicks: Int64,
        static isStatic: Bool = true
    ) -> URL? {
        var components = URLComponents(
            url: session.address.appendingPathComponent("\(isAudio ? "Audio" : "Videos")/\(itemID)/stream"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "static", value: String(isStatic)),
            URLQueryItem(name: "mediaSourceId", value: source.id),
            URLQueryItem(name: "playSessionId", value: playSessionID),
            URLQueryItem(name: "deviceId", value: Self.stableDeviceID()),
            URLQueryItem(name: "startTimeTicks", value: String(startTimeTicks)),
            URLQueryItem(name: "container", value: source.container)
        ].filter { $0.value != nil }
        return components?.url
    }

    private func playbackPlan(
        itemID: String,
        url: URL,
        source: MediaSourceInfo,
        playMethod: String,
        context: PlaybackPlanContext
    ) -> PlaybackPlan {
        let tracks = source.mediaStreams ?? []
        let audioTracks = tracks
            .filter { $0.type == "Audio" }
            .map(playbackTrack)
        let subtitleTracks = tracks
            .filter { $0.type == "Subtitle" }
            .map(playbackTrack)
        return PlaybackPlan(
            itemID: itemID,
            url: url,
            mediaSourceID: source.id,
            playSessionID: context.playSessionID,
            playMethod: playMethod,
            startTimeTicks: context.startTimeTicks,
            audioTracks: audioTracks,
            subtitleTracks: subtitleTracks,
            selectedAudioIndex: context.audioIndex ?? source.defaultAudioStreamIndex,
            selectedSubtitleIndex: context.subtitleIndex ?? source.defaultSubtitleStreamIndex,
            needsSubtitleCorrection: context.needsSubtitleCorrection,
            isConverted: context.isConverted,
            duration: source.runTimeTicks.map { Double($0) / 10_000_000 }
        )
    }

    func playbackTrack(_ stream: MediaStream) -> PlaybackTrack {
        let language = stream.localizedLanguage ?? stream.language
        let name = stream.title
            ?? language
            ?? stream.displayTitle
            ?? "Track \(stream.index)"
        return PlaybackTrack(
            index: stream.index,
            name: name,
            isDefault: stream.isDefault == true,
            language: stream.language,
            isText: stream.isText == true
        )
    }

    func resolvedMediaURL(_ value: String) -> URL? {
        if let absoluteURL = URL(string: value), absoluteURL.scheme != nil {
            return absoluteURL
        }

        var components = URLComponents(url: session.address, resolvingAgainstBaseURL: false)
        guard let relativeComponents = URLComponents(string: value) else { return nil }
        if value.hasPrefix("/") {
            let basePath = session.address.path
            if !basePath.isEmpty, !relativeComponents.path.hasPrefix("\(basePath)/") {
                components?.path = "\(basePath)\(relativeComponents.path)"
            } else {
                components?.path = relativeComponents.path
            }
        } else {
            components?.path += "/\(relativeComponents.path)"
        }
        components?.query = relativeComponents.percentEncodedQuery
        components?.fragment = nil
        return components?.url
    }

    private static func performRequest(
        _ request: URLRequest,
        with urlSession: URLSession
    ) async throws {
        _ = try await validatedData(for: request, with: urlSession)
    }

    /// Sends a request and checks its HTTP status. Cancellation is rethrown as
    /// `CancellationError` so callers can tell a stopped request from a network failure.
    static func validatedData(
        for request: URLRequest,
        with urlSession: URLSession
    ) async throws -> Data {
        do {
            return try await checkedData(for: request, with: urlSession)
        } catch {
            if UserFacingError.isCancellation(error) {
                throw CancellationError()
            }
            Diagnostics.recordFailure(of: request, error: error)
            if let error = error as? JellyfinClientError {
                throw error
            }
            switch (error as? URLError)?.code {
            case .notConnectedToInternet: throw JellyfinClientError.notConnected
            case .appTransportSecurityRequiresSecureConnection: throw JellyfinClientError.insecureAddress
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
                 .serverCertificateNotYetValid:
                throw JellyfinClientError.untrustedCertificate
            default: break
            }
            throw JellyfinClientError.transport(error.localizedDescription)
        }
    }

    private static func checkedData(
        for request: URLRequest,
        with urlSession: URLSession
    ) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw JellyfinClientError.invalidResponse
        }
        if httpResponse.statusCode == 401 {
            throw JellyfinClientError.unauthorized
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw JellyfinClientError.requestFailed(httpResponse.statusCode)
        }
        return data
    }

    private struct PlaybackPlanContext {
        let playSessionID: String?
        let startTimeTicks: Int64
        let audioIndex: Int?
        let subtitleIndex: Int?
        var needsSubtitleCorrection = false
        var isConverted = false
    }

    private static func stableDeviceID() -> String {
        #if os(macOS)
        return ProcessInfo.processInfo.hostName
        #else
        if let identifier = UserDefaults.standard.string(forKey: "easyfin.deviceIdentifier") {
            return identifier
        }
        let identifier = UUID().uuidString
        UserDefaults.standard.set(identifier, forKey: "easyfin.deviceIdentifier")
        return identifier
        #endif
    }

    private static func authorizationHeader(token: String?, deviceID: String) -> String {
        var values = [
            #"Client="\#(ClientIdentity.applicationName)""#,
            #"Device="\#(ClientIdentity.deviceName)""#,
            #"DeviceId="\#(deviceID)""#,
            #"Version="\#(ClientIdentity.applicationVersion)""#
        ]
        if let token {
            values.append(#"Token="\#(token)""#)
        }
        return "MediaBrowser \(values.joined(separator: ", "))"
    }

    private static func perform<T: Decodable>(
        _ request: URLRequest,
        with urlSession: URLSession
    ) async throws -> T {
        let data = try await validatedData(for: request, with: urlSession)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            Diagnostics.recordFailure(of: request, error: error)
            throw JellyfinClientError.decodingFailed
        }
    }

    private struct CreatePlaylistRequest: Encodable {
        let name: String
        let ids: [String]
        let userID: String
        let mediaType: String?

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CreatePlaylistKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(ids, forKey: .ids)
            try container.encode(userID, forKey: .userID)
            try container.encodeIfPresent(mediaType, forKey: .mediaType)
        }
    }

    private struct PositionUpdate: Encodable {
        let positionTicks: Int64

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: PositionKeys.self)
            try container.encode(positionTicks, forKey: .positionTicks)
        }
    }

    private struct UpdatePlaylistRequest: Encodable {
        let name: String

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: UpdatePlaylistKeys.self)
            try container.encode(name, forKey: .name)
        }
    }

    private struct PlaylistCreationResult: Decodable {
        let id: String

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: PlaylistCreationKeys.self)
            id = try container.decode(String.self, forKey: .id)
        }
    }

    private enum PositionKeys: String, CodingKey {
        case positionTicks = "PlaybackPositionTicks"
    }

    private enum CreatePlaylistKeys: String, CodingKey {
        case name = "Name"
        case ids = "Ids"
        case userID = "UserId"
        case mediaType = "MediaType"
    }

    private enum UpdatePlaylistKeys: String, CodingKey {
        case name = "Name"
    }

    private enum PlaylistCreationKeys: String, CodingKey {
        case id = "Id"
    }
}
