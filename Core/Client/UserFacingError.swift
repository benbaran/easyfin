import Foundation

public struct UserFacingError: Equatable, Sendable {
    public let title: String
    public let message: String

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    /// Whether the error only means a request was stopped (for example, the person left the screen).
    /// These should not be shown to the person as failures.
    public static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        return false
    }

    public static func presentation(for error: Error) -> UserFacingError {
        if isCancellation(error) {
            return UserFacingError(
                title: "Request stopped",
                message: "You can try that again when you're ready."
            )
        }
        if let jellyfinError = error as? JellyfinClientError {
            return presentation(for: jellyfinError)
        }
        if let error = error as? URLError, error.code == .notConnectedToInternet {
            return presentation(for: .notConnected)
        }
        if error is URLError {
            return UserFacingError(
                title: "Library unavailable",
                message: "We couldn't reach your library. Check the Wi-Fi connection and try again."
            )
        }
        if error is CredentialStoreError {
            return UserFacingError(
                title: "Saved sign-in unavailable",
                message: "We couldn't access your saved sign-in. Sign in again to continue."
            )
        }
        return UserFacingError(
            title: "Something went wrong",
            message: "\(ClientIdentity.applicationName) couldn't finish that request. Try again in a moment."
        )
    }

    public static func message(for error: Error) -> String {
        presentation(for: error).message
    }

    private static func presentation(for error: JellyfinClientError) -> UserFacingError {
        switch error {
        case .invalidServerURL:
            return UserFacingError(
                title: "Check the address",
                message: "Enter the address your media setup person gave you, then try again."
            )
        case .unauthorized:
            return UserFacingError(
                title: "We couldn't sign you in",
                message: "Check your username and password, or sign in with a code instead."
            )
        case .quickConnectDisabled:
            return UserFacingError(
                title: "Codes aren't available",
                message: "Your library doesn't allow signing in with a code. Use your username and password instead."
            )
        case .quickConnectExpired:
            return UserFacingError(
                title: "Code expired",
                message: "Get a new code and try again."
            )
        case .invalidResponse, .decodingFailed:
            return UserFacingError(
                title: "We couldn't read that",
                message: "Your library sent something \(ClientIdentity.applicationName) couldn't read. Try again in a moment."
            )
        case .notConnected:
            return UserFacingError(
                title: "You're not connected",
                message: "Connect this device to Wi-Fi, then try again. If it's already connected, open \(ClientIdentity.settingsName) and "
                    + "let \(ClientIdentity.applicationName) use the local network."
            )
        case .startupWizardIncomplete, .insecureAddress, .untrustedCertificate, .serverTooOld:
            return setupPresentation(for: error)
        case .transport:
            return UserFacingError(
                title: "Library unavailable",
                message: "We couldn't reach your library. Check the Wi-Fi connection and try again."
            )
        default:
            return playbackPresentation(for: error)
        }
    }

    /// Problems that only the person who manages the library can solve.
    private static func setupPresentation(for error: JellyfinClientError) -> UserFacingError {
        switch error {
        case .insecureAddress:
            return UserFacingError(
                title: "Check the address",
                message: "Your library doesn't have a secure connection at this address. Check the spelling, or ask the person who "
                    + "set it up for an address that starts with https."
            )
        case .untrustedCertificate:
            return UserFacingError(
                title: "Connection not trusted",
                message: "Your library answered, but this device can't confirm that the connection is safe. Ask the person who "
                    + "set it up to renew its security certificate, or to use one that Apple devices trust."
            )
        case .serverTooOld:
            return UserFacingError(
                title: "This library needs an update",
                message: "\(ClientIdentity.applicationName) can't open this library because it's an older version. Ask the person who "
                    + "manages it to update it."
            )
        default:
            return UserFacingError(
                title: "This library isn't ready yet",
                message: "The person who manages this library needs to finish its initial setup. Ask them to complete it, then try again."
            )
        }
    }

    private static func playbackPresentation(for error: JellyfinClientError) -> UserFacingError {
        switch error {
        case .noCompatiblePlayback:
            return UserFacingError(
                title: "This video can't play",
                message: "Your library can't change this video into a kind that plays here. Another version of it may work."
            )
        case .playbackNotAllowed:
            return UserFacingError(
                title: "This video can't play",
                message: "This account isn't allowed to play this video. Ask the person who manages your library."
            )
        case .tooManyVideosPlaying:
            return UserFacingError(
                title: "Too many videos are playing",
                message: "Your library is already playing as many videos as it can. Stop one, then try again."
            )
        case .titleMissing:
            return UserFacingError(
                title: "This isn't available",
                message: "Your library doesn't have this anymore."
            )
        default:
            return UserFacingError(
                title: "Request didn't finish",
                message: "Your library couldn't complete that request. Try again in a moment."
            )
        }
    }
}
