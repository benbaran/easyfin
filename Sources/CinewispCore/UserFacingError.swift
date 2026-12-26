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
        case .startupWizardIncomplete:
            return UserFacingError(
                title: "This library isn't ready yet",
                message: "The person who manages this library needs to finish its initial setup. Ask them to complete it, then try again."
            )
        case .unauthorized:
            return UserFacingError(
                title: "We couldn't sign you in",
                message: "Check your username and password, or use Quick Connect instead."
            )
        case .quickConnectDisabled:
            return UserFacingError(
                title: "Quick Connect isn't available",
                message: "Use your username and password, or turn on Quick Connect in your library."
            )
        case .quickConnectExpired:
            return UserFacingError(
                title: "Code expired",
                message: "Generate a new Quick Connect code and try again."
            )
        case .noCompatiblePlayback:
            return UserFacingError(
                title: "This video can't play",
                message: "Try again, or choose a different version of the video."
            )
        case .invalidResponse, .decodingFailed:
            return UserFacingError(
                title: "We couldn't read that",
                message: "Your library sent something \(ClientIdentity.applicationName) couldn't read. Try again in a moment."
            )
        case .requestFailed:
            return UserFacingError(
                title: "Request didn't finish",
                message: "Your library couldn't complete that request. Try again in a moment."
            )
        case .notConnected:
            return UserFacingError(
                title: "You're not connected",
                message: "Connect this device to Wi-Fi, then try again. If it's already connected, open Settings and let "
                    + "\(ClientIdentity.applicationName) use the local network."
            )
        case .transport:
            return UserFacingError(
                title: "Library unavailable",
                message: "We couldn't reach your library. Check the Wi-Fi connection and try again."
            )
        }
    }
}
