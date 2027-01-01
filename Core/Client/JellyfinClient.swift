import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class JellyfinClient: Sendable {
    /// Jellyfin 10.12 and later disable the legacy `X-Emby-*` and `X-MediaBrowser-Token`
    /// headers by default, so every request uses the standard `Authorization` header.
    static let authorizationHeaderName = "Authorization"
    public let session: JellyfinSession
    let urlSession: URLSession
    let artworkCache: ArtworkCache?
    static let apiURLSession = URLSession(configuration: apiURLSessionConfiguration())

    /// For pictures that nobody is waiting for: one at a time, after everything else, and only without a data allowance.
    static let preparationURLSession: URLSession = {
        let configuration = apiURLSessionConfiguration()
        configuration.networkServiceType = .background
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.allowsExpensiveNetworkAccess = false
        configuration.allowsConstrainedNetworkAccess = false
        return URLSession(configuration: configuration)
    }()

    let preparationURLSession: URLSession
    let savedAnswers: SavedAnswers?
    let answerSource: AnswerSource

    public convenience init(session: JellyfinSession) {
        self.init(
            session: session, urlSession: Self.apiURLSession, preparationURLSession: Self.preparationURLSession,
            artworkCache: .shared, savedAnswers: .shared
        )
    }

    public convenience init(
        session: JellyfinSession,
        urlSession: URLSession,
        artworkCache: ArtworkCache? = nil,
        savedAnswers: SavedAnswers? = nil
    ) {
        self.init(
            session: session, urlSession: urlSession, preparationURLSession: urlSession,
            artworkCache: artworkCache, savedAnswers: savedAnswers
        )
    }

    private init(
        session: JellyfinSession,
        urlSession: URLSession,
        preparationURLSession: URLSession,
        artworkCache: ArtworkCache?,
        savedAnswers: SavedAnswers?,
        answerSource: AnswerSource = .library
    ) {
        self.session = session
        self.urlSession = urlSession
        self.preparationURLSession = preparationURLSession
        self.artworkCache = artworkCache
        self.savedAnswers = savedAnswers
        self.answerSource = answerSource
    }

    /// The same client, answering questions about titles from somewhere else.
    func answering(from source: AnswerSource) -> JellyfinClient {
        JellyfinClient(
            session: session, urlSession: urlSession, preparationURLSession: preparationURLSession,
            artworkCache: artworkCache, savedAnswers: savedAnswers, answerSource: source
        )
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
                deviceID: ClientIdentity.deviceID
            )
        ]
    }

    func delete(path: String) async throws {
        var request = authenticatedRequest(path: path, query: [:])
        request.httpMethod = "DELETE"
        try await Self.performRequest(request, with: urlSession)
    }

    func request<T: Decodable>(path: String, query: [String: String]) async throws -> T {
        // Whoever only wants what's saved doesn't want to wait for the library.
        guard answerSource != .saved else { throw JellyfinClientError.notConnected }
        return try await Self.perform(authenticatedRequest(path: path, query: query), with: urlSession)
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
            Self.authorizationHeader(token: session.accessToken, deviceID: ClientIdentity.deviceID),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        return request
    }

    static func performRequest(
        _ request: URLRequest,
        with urlSession: URLSession
    ) async throws {
        _ = try await validatedData(for: request, with: urlSession)
    }

    /// Sends a request and checks its HTTP status. Cancellation is rethrown as
    /// `CancellationError` so callers can tell a stopped request from a network failure.
    static func validatedData(
        for request: URLRequest,
        with urlSession: URLSession,
        delegate: (any URLSessionTaskDelegate)? = nil
    ) async throws -> Data {
        do {
            return try await checkedData(for: request, with: urlSession, delegate: delegate)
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
        with urlSession: URLSession,
        delegate: (any URLSessionTaskDelegate)?
    ) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request, delegate: delegate)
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

    static func authorizationHeader(token: String?, deviceID: String) -> String {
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

    static func perform<T: Decodable>(
        _ request: URLRequest,
        with urlSession: URLSession
    ) async throws -> T {
        try decode(try await validatedData(for: request, with: urlSession), from: request)
    }

    static func decode<T: Decodable>(_ data: Data, from request: URLRequest) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            Diagnostics.recordFailure(of: request, error: error)
            throw JellyfinClientError.decodingFailed
        }
    }
}
