import Foundation
import Observation

/// Who is signed in, and the profiles saved on this device.
@MainActor
@Observable
final class AccountModel {
    static let sessionExpiredMessage = "For your security, you've been signed out. Sign in again to keep watching."

    private(set) var session: JellyfinSession?
    private(set) var savedProfiles: [SavedProfile] = []
    /// Changes whenever someone signs in or out, or switches profiles.
    private(set) var revision = 0
    var errorMessage: String?

    private let credentialStore: CredentialStore
    private let servers: ServerFinder
    private let recentSearches: RecentSearchesStore
    private let makeClient: @MainActor (JellyfinSession) -> JellyfinClient
    /// Clears what belonged to the previous profile.
    @ObservationIgnored var onChange: @MainActor () -> Void = {}

    init(
        credentialStore: CredentialStore,
        servers: ServerFinder,
        recentSearches: RecentSearchesStore,
        makeClient: @escaping @MainActor (JellyfinSession) -> JellyfinClient
    ) {
        self.credentialStore = credentialStore
        self.servers = servers
        self.recentSearches = recentSearches
        self.makeClient = makeClient
        if let samples = AppState.samples {
            if let session = samples.initialSession {
                completeSampleSignIn(session)
            }
            return
        }
        do {
            session = try credentialStore.load()
            savedProfiles = try credentialStore.loadProfiles()
        } catch {
            errorMessage = UserFacingError.message(for: error)
        }
    }

    var client: JellyfinClient? {
        session.map(makeClient)
    }

    /// What the current profile looked for lately, newest first.
    var searches: [String] {
        session.map { recentSearches.searches(forProfile: SavedProfile.identifier(for: $0)) } ?? []
    }

    func rememberSearch(_ search: String) {
        guard let session else { return }
        recentSearches.remember(search, forProfile: SavedProfile.identifier(for: session))
    }

    func clearSearches() {
        guard let session else { return }
        recentSearches.removeSearches(forProfile: SavedProfile.identifier(for: session))
    }

    func signIn(server: String, username: String, password: String) async throws {
        if let samples = AppState.samples {
            completeSampleSignIn(try await samples.signIn(username: username, isAddingProfile: session != nil))
            return
        }
        guard let serverURL = JellyfinURL.normalizedServerURL(from: server) else {
            throw JellyfinClientError.invalidServerURL
        }
        let discoveredServer = try await JellyfinClient.validateServer(at: serverURL)
        let newSession = try await JellyfinClient.signIn(
            serverURL: discoveredServer.address,
            username: username,
            password: password,
            deviceID: deviceIdentifier()
        )
        try Task.checkCancellation()
        try completeSignIn(newSession, server: discoveredServer)
    }

    func beginQuickConnect(at serverURL: URL) async throws -> QuickConnectRequest {
        if let samples = AppState.samples {
            return samples.quickConnectRequest
        }
        let isEnabled = try await JellyfinClient.isQuickConnectEnabled(
            at: serverURL,
            deviceID: deviceIdentifier()
        )
        guard isEnabled else {
            throw JellyfinClientError.quickConnectDisabled
        }
        return try await JellyfinClient.beginQuickConnect(
            at: serverURL,
            deviceID: deviceIdentifier()
        )
    }

    func completeQuickConnect(
        at serverURL: URL,
        secret: String,
        timeout: TimeInterval = 300
    ) async throws {
        if let samples = AppState.samples {
            completeSampleSignIn(try await samples.quickConnect(at: serverURL, isAddingProfile: session != nil))
            return
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try Task.checkCancellation()
            if try await JellyfinClient.quickConnectIsAuthorized(
                at: serverURL,
                secret: secret,
                deviceID: deviceIdentifier()
            ) {
                let newSession = try await JellyfinClient.finishQuickConnect(
                    at: serverURL,
                    secret: secret,
                    deviceID: deviceIdentifier()
                )
                let server = try await JellyfinClient.validateServer(at: serverURL)
                try Task.checkCancellation()
                try completeSignIn(newSession, server: server)
                return
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw JellyfinClientError.quickConnectExpired
    }

    /// Returns text to show for a failed request, or `nil` when nothing should be shown.
    ///
    /// Stopped requests (for example, after leaving a screen) are not failures. When the
    /// server rejects the saved sign-in, the session ends and sign-in explains why.
    func presentableMessage(for error: Error) -> String? {
        if UserFacingError.isCancellation(error) {
            return nil
        }
        if let clientError = error as? JellyfinClientError,
           clientError == .unauthorized,
           session != nil {
            expireSession()
            return nil
        }
        return UserFacingError.message(for: error)
    }

    /// Returns false when the profile is no longer saved.
    @discardableResult
    func switchProfile(_ profile: SavedProfile) throws -> Bool {
        if AppState.samples != nil {
            guard savedProfiles.contains(profile) else { return false }
            session = profile.session
        } else {
            guard let newSession = try credentialStore.activate(profile.id) else { return false }
            session = newSession
            savedProfiles = try credentialStore.loadProfiles()
        }
        didChange()
        return true
    }

    func removeProfile(_ profile: SavedProfile) throws {
        if AppState.samples != nil {
            savedProfiles.removeAll { $0.id == profile.id }
            if profile.id == SavedProfile.identifier(for: session ?? profile.session) {
                session = savedProfiles.first?.session
            }
        } else {
            session = try credentialStore.remove(profile.id)
            endOnServer([profile.session])
            Task { await ArtworkCache.shared.removePictures(forProfile: profile.id) }
            savedProfiles = try credentialStore.loadProfiles()
        }
        recentSearches.removeSearches(forProfile: profile.id)
        didChange()
    }

    func signOut() {
        do {
            let endedSessions = savedProfiles.map(\.session)
            try credentialStore.delete()
            endOnServer(endedSessions)
            Task { await ArtworkCache.shared.removeAll() }
            session = nil
            savedProfiles = []
            recentSearches.removeAll()
            didChange()
        } catch {
            errorMessage = UserFacingError.message(for: error)
        }
    }

    private func completeSignIn(_ newSession: JellyfinSession, server: DiscoveredServer) throws {
        try credentialStore.save(newSession, serverName: server.name)
        session = newSession
        savedProfiles = try credentialStore.loadProfiles()
        servers.remember(server)
        didChange()
    }

    private func completeSampleSignIn(_ newSession: JellyfinSession) {
        guard let samples = AppState.samples else { return }
        session = newSession
        savedProfiles = samples.profiles(savedProfiles, afterSigningInTo: newSession)
        didChange()
    }

    /// Ends a session the server no longer accepts and returns to sign-in with a plain explanation.
    private func expireSession() {
        guard let expiredSession = session else { return }
        let profileID = SavedProfile.identifier(for: expiredSession)
        session = nil
        recentSearches.removeSearches(forProfile: profileID)
        Task { await ArtworkCache.shared.removePictures(forProfile: profileID) }
        didChange()
        errorMessage = Self.sessionExpiredMessage
        if AppState.samples != nil {
            savedProfiles.removeAll { $0.id == profileID }
            return
        }
        do {
            _ = try credentialStore.remove(profileID)
            savedProfiles = try credentialStore.loadProfiles()
        } catch {
            // The person still lands on sign-in. If the rejected sign-in couldn't be removed,
            // the next launch is rejected the same way and returns here, so explain the
            // stored sign-in problem rather than hiding it.
            errorMessage = UserFacingError.message(for: error)
        }
    }

    private func didChange() {
        errorMessage = nil
        revision += 1
        onChange()
    }

    /// Signing out on this device never waits for the server, which may be turned off or out of reach.
    private func endOnServer(_ sessions: [JellyfinSession]) {
        guard AppState.samples == nil else { return }
        for session in sessions {
            let client = makeClient(session)
            Task {
                try? await client.signOut()
            }
        }
    }

    private func deviceIdentifier() -> String {
        if let identifier = UserDefaults.standard.string(forKey: "easyfin.deviceIdentifier") {
            return identifier
        }
        let identifier = UUID().uuidString
        UserDefaults.standard.set(identifier, forKey: "easyfin.deviceIdentifier")
        return identifier
    }
}
