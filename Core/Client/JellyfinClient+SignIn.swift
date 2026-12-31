import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Signing in and out, on this device and on others.
extension JellyfinClient {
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

    public func accountLanguages() async throws -> AccountLanguages {
        try await request(path: "Users/Me", query: [:])
    }

    /// Tells the server that the device showing this code belongs to the person who's signed in here.
    func approval(code: String) async throws -> Bool {
        var request = authenticatedRequest(path: "QuickConnect/Authorize", query: ["code": code])
        request.httpMethod = "POST"
        return try await Self.perform(request, with: urlSession)
    }
}
