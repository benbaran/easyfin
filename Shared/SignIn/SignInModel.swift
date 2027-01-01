import CinewispCore
import Observation

/// Connects to a library and signs in, one step at a time. Pressing a button twice never does anything twice.
@MainActor
@Observable
final class SignInModel {
    enum Field {
        case address
        case username
        case password
    }

    var address = ""
    var username = ""
    var password = ""
    /// What still has to be filled in. The screen goes there, which explains more than a faint button would.
    var missingField: Field?
    private(set) var library: DiscoveredServer?
    /// What to type on a device that's already signed in.
    private(set) var code: String?
    private(set) var isWorking = false
    private(set) var errorMessage: String?

    private var signingIn: Task<Void, Never>?
    private var waitingForApproval: Task<Void, Never>?

    // MARK: The library

    /// - Returns: The library if it answers, and `nil` if it doesn't or another one is still being asked.
    func connect(to candidate: DiscoveredServer, appState: AppState) async -> DiscoveredServer? {
        await connect(toAddress: candidate.address.absoluteString, appState: appState)
    }

    func connectToTypedAddress(appState: AppState) async -> DiscoveredServer? {
        guard !address.isEmpty else {
            missingField = .address
            return nil
        }
        return await connect(toAddress: address, appState: appState)
    }

    private func connect(toAddress value: String, appState: AppState) async -> DiscoveredServer? {
        guard !isWorking else { return nil }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let found = try await appState.servers.resolve(value)
            appState.account.errorMessage = nil
            library = found
            address = found.address.absoluteString
            return found
        } catch {
            errorMessage = UserFacingError.message(for: error)
            return nil
        }
    }

    func chooseAnotherLibrary() {
        forgetCode()
        library = nil
    }

    // MARK: Signing in

    @discardableResult
    func signIn(appState: AppState) -> Task<Void, Never>? {
        guard !username.isEmpty else {
            missingField = .username
            return nil
        }
        return begin { [self] library in
            do {
                try await appState.account.signIn(
                    server: library.address.absoluteString, username: username, password: password
                )
                password = ""
            } catch JellyfinClientError.unauthorized where password.isEmpty {
                // Some people have no password, so it's only asked for when it's needed.
                errorMessage = "Check the name, and type the password too if there is one."
                missingField = .password
            }
        }
    }

    /// Shows a code to type on another device, and signs in once someone did.
    @discardableResult
    func showCode(appState: AppState) -> Task<Void, Never>? {
        begin { [self] library in
            let request = try await appState.account.beginQuickConnect(at: library.address)
            try Task.checkCancellation()
            code = request.code
            waitingForApproval = Task {
                do {
                    try await appState.account.completeQuickConnect(at: library.address, secret: request.secret)
                } catch {
                    guard !UserFacingError.isCancellation(error) else { return }
                    errorMessage = UserFacingError.message(for: error)
                    code = nil
                }
            }
        }
    }

    private func begin(_ step: @escaping @MainActor (DiscoveredServer) async throws -> Void) -> Task<Void, Never>? {
        guard !isWorking, let library else { return nil }
        // Right away, because a second press can come before the task starts.
        isWorking = true
        errorMessage = nil
        let task = Task {
            defer { isWorking = false }
            do {
                try await step(library)
            } catch {
                guard !UserFacingError.isCancellation(error) else { return }
                errorMessage = UserFacingError.message(for: error)
            }
        }
        signingIn = task
        return task
    }

    func forgetCode() {
        waitingForApproval?.cancel()
        waitingForApproval = nil
        code = nil
    }

    /// Someone left the screen.
    func cancel() {
        signingIn?.cancel()
        signingIn = nil
        forgetCode()
    }
}
