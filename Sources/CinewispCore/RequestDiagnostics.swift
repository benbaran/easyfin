import Foundation
import OSLog

extension JellyfinClientError: DiagnosticError {
    var diagnosticSummary: String {
        switch self {
        case .requestFailed(let status): "HTTP \(status)"
        case .transport: "connection"
        default: String(describing: self)
        }
    }
}

extension Diagnostics {
    private static let endpointWords: Set<String> = [
        "Artists", "Audio", "AuthenticateByName", "AuthenticateWithQuickConnect", "Connect", "Enabled", "Episodes",
        "Genres", "Images", "Info", "Initiate", "Items", "Latest", "Logout", "MediaSegments", "Move", "NextUp",
        "PlaybackInfo", "Playing", "Playlists", "Progress", "Public", "QuickConnect", "Resume", "Seasons", "Sessions",
        "Shows", "Similar", "Stopped", "Studios", "System", "Trickplay", "UserFavoriteItems", "UserItems",
        "UserPlayedItems", "UserViews", "Users", "Videos", "Years"
    ]

    static func recordFailure(of request: URLRequest, error: Error) {
        let endpoint = endpoint(of: request)
        // Searching the network asks many addresses that have no server, so those failures aren't kept.
        let level: OSLogType = endpoint.hasSuffix("System/Info/Public") ? .debug : .error
        logger(.network).log(
            level: level,
            "\(endpoint, privacy: .public) failed: \(summary(of: error), privacy: .public)"
        )
    }

    /// The method and the fixed parts of the path. Anything else, such as an identifier, becomes `*`.
    static func endpoint(of request: URLRequest) -> String {
        let path = (request.url?.pathComponents ?? [])
            .drop { !endpointWords.contains($0) }
            .map { endpointWords.contains($0) ? $0 : "*" }
        return "\(request.httpMethod ?? "GET") \(path.joined(separator: "/"))"
    }
}
