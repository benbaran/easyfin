import Foundation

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
