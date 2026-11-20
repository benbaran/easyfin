import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum JellyfinClientError: LocalizedError, Equatable, Sendable {
    case invalidServerURL
    case invalidResponse
    case unauthorized
    case quickConnectDisabled
    case quickConnectExpired
    case requestFailed(Int)
    case decodingFailed
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "Enter a valid HTTP or HTTPS server URL."
        case .invalidResponse:
            return "The server returned an invalid response."
        case .unauthorized:
            return "The username or password was not accepted."
        case .quickConnectDisabled:
            return "Quick Connect is not enabled on this server."
        case .quickConnectExpired:
            return "The Quick Connect code expired. Generate a new code and try again."
        case .requestFailed(let status):
            return "The server returned an error (HTTP \(status))."
        case .decodingFailed:
            return "The server response could not be read."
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

    public static func serverCandidates(from value: String) -> [URL] {
        guard let normalized = normalizedServerURL(from: value) else { return [] }
        guard normalized.port == nil, normalized.path.isEmpty else { return [normalized] }
        let base = normalized.absoluteString
        let defaultPortURL = normalized.scheme == "https"
            ? URL(string: "\(base):8920")
            : URL(string: "\(base):8096")
        return [normalized, defaultPortURL].compactMap { $0 }
    }
}

public final class JellyfinClient: @unchecked Sendable {
    private static let applicationName = "EasyFin"
    private static let applicationVersion = "1.0.0"

    public let session: JellyfinSession
    private let urlSession: URLSession

    public init(session: JellyfinSession, urlSession: URLSession = .shared) {
        self.session = session
        self.urlSession = urlSession
    }

    public static func signIn(
        serverURL: URL,
        username: String,
        password: String,
        deviceID: String,
        urlSession: URLSession = .shared
    ) async throws -> JellyfinSession {
        var request = URLRequest(url: serverURL.appendingPathComponent("Users/AuthenticateByName"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authorizationHeader(token: nil, deviceID: deviceID), forHTTPHeaderField: "X-Emby-Authorization")
        request.httpBody = try JSONEncoder().encode(
            ["Username": username, "Pw": password]
        )

        let response: AuthenticationResult = try await perform(request, with: urlSession)
        return JellyfinSession(
            serverURL: serverURL,
            accessToken: response.accessToken,
            userID: response.user.id,
            username: response.user.name
        )
    }

    public static func validateServer(
        at serverURL: URL,
        urlSession: URLSession = .shared
    ) async throws -> DiscoveredServer {
        let request = URLRequest(url: serverURL.appendingPathComponent("System/Info/Public"))
        let info: PublicSystemInfo = try await perform(request, with: urlSession)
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
        urlSession: URLSession = .shared
    ) async throws -> Bool {
        var request = URLRequest(url: serverURL.appendingPathComponent("QuickConnect/Enabled"))
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: "X-Emby-Authorization"
        )
        return try await perform(request, with: urlSession)
    }

    public static func beginQuickConnect(
        at serverURL: URL,
        deviceID: String,
        urlSession: URLSession = .shared
    ) async throws -> QuickConnectRequest {
        var request = URLRequest(url: serverURL.appendingPathComponent("QuickConnect/Initiate"))
        request.httpMethod = "POST"
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: "X-Emby-Authorization"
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
        urlSession: URLSession = .shared
    ) async throws -> Bool {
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
            forHTTPHeaderField: "X-Emby-Authorization"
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
        urlSession: URLSession = .shared
    ) async throws -> JellyfinSession {
        var request = URLRequest(
            url: serverURL.appendingPathComponent("Users/AuthenticateWithQuickConnect")
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            authorizationHeader(token: nil, deviceID: deviceID),
            forHTTPHeaderField: "X-Emby-Authorization"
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

    public func libraries() async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "UserViews",
            query: ["userId": session.userID, "includeExternalContent": "false"]
        )
        return result.items
    }

    public func items(parentID: String? = nil, searchTerm: String? = nil) async throws -> [JellyfinItem] {
        var query = [
            "userId": session.userID,
            "sortBy": "SortName",
            "sortOrder": "Ascending",
            "recursive": parentID == nil ? "false" : "false",
            "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags"
        ]
        if let parentID {
            query["parentId"] = parentID
        }
        if let searchTerm, !searchTerm.isEmpty {
            query["searchTerm"] = searchTerm
            query["recursive"] = "true"
        }
        let result: ItemsResponse = try await request(path: "Items", query: query)
        return result.items
    }

    public func item(id: String) async throws -> JellyfinItem {
        try await request(path: "Items/\(id)", query: ["userId": session.userID])
    }

    public func imageURL(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) -> URL? {
        var components = URLComponents(
            url: session.serverURL.appendingPathComponent("Items/\(item.id)/Images/\(type)"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "90"),
            URLQueryItem(name: "api_key", value: session.accessToken)
        ]
        return components?.url
    }

    public func playbackURL(for item: JellyfinItem) -> URL? {
        var components = URLComponents(
            url: session.serverURL.appendingPathComponent("Videos/\(item.id)/stream"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "Static", value: "true"),
            URLQueryItem(name: "api_key", value: session.accessToken)
        ]
        return components?.url
    }

    private func request<T: Decodable>(path: String, query: [String: String]) async throws -> T {
        guard var components = URLComponents(
            url: session.serverURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw JellyfinClientError.invalidServerURL
        }
        components.queryItems = query.map(URLQueryItem.init)

        guard let url = components.url else {
            throw JellyfinClientError.invalidServerURL
        }
        var request = URLRequest(url: url)
        request.setValue(
            Self.authorizationHeader(token: session.accessToken, deviceID: Self.stableDeviceID()),
            forHTTPHeaderField: "X-Emby-Authorization"
        )
        request.setValue(session.accessToken, forHTTPHeaderField: "X-MediaBrowser-Token")
        return try await Self.perform(request, with: urlSession)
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
            #"Client="\#(applicationName)""#,
            #"Device="Apple""#,
            #"DeviceId="\#(deviceID)""#,
            #"Version="\#(applicationVersion)""#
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
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw JellyfinClientError.transport(error.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw JellyfinClientError.invalidResponse
        }
        if httpResponse.statusCode == 401 {
            throw JellyfinClientError.unauthorized
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw JellyfinClientError.requestFailed(httpResponse.statusCode)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw JellyfinClientError.decodingFailed
        }
    }
}
