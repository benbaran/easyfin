import CinewispCore
import Foundation
import Observation

/// Who is signed in, and the profiles saved on this device.
@MainActor
@Observable
final class AccountModel {
    static let sessionExpiredMessage = "For your security, you've been signed out. Sign in again to keep watching."

    static let elsewhereMessage = "Your library isn't on this Wi-Fi. It works again on your home Wi-Fi. "
        + "To watch from other places too, set up Watch Away from Home in Profile."

    private(set) var session: JellyfinSession?
    private(set) var savedProfiles: [SavedProfile] = []
    /// Changes whenever someone signs in or out, or switches profiles.
    private(set) var revision = 0
    var errorMessage: String?
    /// Whether several people share this device and nobody said who's watching since the app opened.
    private(set) var isChoosingProfile = false
    /// Whether someone else's server answers at the library's address, as in a home that uses the same numbers.
    private var isElsewhere = false

    private let credentialStore: CredentialStore
    private let servers: ServerFinder
    private let recentSearches: RecentSearchesStore
    private let makeClient: @MainActor (JellyfinSession) -> JellyfinClient
    private let locator: ServerLocator
    /// Asks the server whether the sign-in still works, before giving it up.
    private var signInCheck: Task<Void, Never>?
    /// Whether saved sign-ins couldn't be read yet, which happens until the device is first unlocked.
    private var isWaitingForSavedSignIns = false
    /// Clears what belonged to the previous profile.
    @ObservationIgnored var onChange: @MainActor () -> Void = {}

    init(
        credentialStore: CredentialStore,
        servers: ServerFinder,
        recentSearches: RecentSearchesStore,
        locator: ServerLocator = ServerLocator(),
        makeClient: @escaping @MainActor (JellyfinSession) -> JellyfinClient
    ) {
        self.credentialStore = credentialStore
        self.servers = servers
        self.recentSearches = recentSearches
        self.makeClient = makeClient
        self.locator = locator
        if let samples = AppState.samples {
            if let session = samples.initialSession {
                completeSampleSignIn(session)
                isChoosingProfile = samples.asksWhoIsWatching
            }
            return
        }
        restoreSavedSignIns()
    }

    /// Reads the saved sign-ins again if they weren't available when the app started.
    func restoreIfNeeded() {
        guard isWaitingForSavedSignIns, session == nil else { return }
        restoreSavedSignIns()
        if session != nil {
            didChange()
        }
    }

    private func restoreSavedSignIns() {
        do {
            session = try credentialStore.load()
            savedProfiles = try credentialStore.loadProfiles()
            isWaitingForSavedSignIns = false
            isChoosingProfile = session != nil && savedProfiles.count > 1
        } catch {
            isWaitingForSavedSignIns = true
            errorMessage = UserFacingError.message(for: error)
        }
    }

    // MARK: Finding the server

    /// The saved server behind the current profile.
    var server: SavedServer? {
        session.flatMap { servers.server(for: $0) }
    }

    /// Switches to whichever of the server's addresses answers now.
    /// - Parameter searchesNearby: Also looks on this network, in case the server's address changed.
    /// - Returns: Whether requests now go somewhere else.
    @discardableResult
    func locateServer(searchesNearby: Bool = false) async -> Bool {
        guard AppState.samples == nil, let session else { return false }
        guard let server = await knownServer(for: session) else { return false }
        let addresses = Self.addresses(of: server, for: session)
        if addresses.count > 1 || searchesNearby,
           let address = await locator.firstReachable(addresses, serverID: server.id) {
            return use(address, for: session)
        }
        if searchesNearby, let found = await locator.findNearby(serverID: server.id),
           ServerLocator.canSwitch(from: session.serverURL, to: found.address) {
            servers.noticed(found)
            return use(found.address, for: session)
        }
        // Encryption already proves who's there.
        let isElsewhere = session.address.scheme == "http"
            ? await locator.isAnotherServer(at: session.address, serverID: server.id) : false
        if isCurrent(session) {
            self.isElsewhere = isElsewhere
        }
        return false
    }

    /// Everywhere to look for a profile's server. Someone typed the address that a profile uses, so it always counts.
    private static func addresses(of server: SavedServer, for session: JellyfinSession) -> [URL] {
        var addresses: [URL] = []
        for address in [session.address, session.serverURL] + server.addresses where !addresses.contains(address) {
            if address == session.address || address == server.awayAddress
                || ServerLocator.canSwitch(from: session.serverURL, to: address) {
                addresses.append(address)
            }
        }
        return addresses
    }

    private func isCurrent(_ other: JellyfinSession) -> Bool {
        session.map { SavedProfile.identifier(for: $0) } == SavedProfile.identifier(for: other)
    }

    private func use(_ address: URL, for located: JellyfinSession) -> Bool {
        // Someone may have switched profiles while the server was answering.
        guard let session, isCurrent(located) else { return false }
        let wasElsewhere = isElsewhere
        isElsewhere = false
        guard session.address != address else { return wasElsewhere }
        self.session = session.using(address)
        return true
    }

    /// Profiles saved by early versions don't say which server they belong to, so it's asked once.
    private func knownServer(for session: JellyfinSession) async -> SavedServer? {
        if let server = servers.server(for: session) {
            return server
        }
        guard let found = try? await locator.identify(session.address) else { return nil }
        servers.noticed(found)
        return servers.server(for: session)
    }

    /// Checks and saves an address for watching away from home.
    func setAwayAddress(_ value: String) async throws {
        guard let server else { throw JellyfinClientError.invalidServerURL }
        let candidates = JellyfinURL.serverCandidates(from: value)
        guard !candidates.isEmpty else { throw JellyfinClientError.invalidServerURL }
        if AppState.samples != nil {
            servers.setAwayAddress(candidates.first, for: server)
            return
        }
        if let address = await locator.preferredReachable(candidates, serverID: server.id) {
            servers.setAwayAddress(address, for: server)
            return
        }
        throw AwayAddressError.noAnswer
    }

    func removeAwayAddress() {
        guard let server else { return }
        servers.setAwayAddress(nil, for: server)
        session = session.map { $0.using($0.serverURL) }
    }

    // MARK: Changing a profile

    /// Pictures that were chosen just now, by profile.
    private(set) var newPictures: [String: Data] = [:]

    /// The saved server behind a profile, even if someone else is watching.
    func server(of profile: SavedProfile) -> SavedServer? {
        servers.server(for: profile.session)
    }

    /// Where a profile's server answers, as far as anyone knows.
    func address(of profile: SavedProfile) -> URL {
        if let session, isCurrent(profile.session) { return session.address }
        return server(of: profile)?.address ?? profile.session.address
    }

    func changePassword(of profile: SavedProfile, from current: String, to new: String) async throws {
        if let samples = AppState.samples {
            try samples.changePassword(from: current)
            return
        }
        try await client(for: profile).changePassword(from: current, to: new)
    }

    /// - Parameter photo: A photo as it was taken, in any size.
    func setPicture(_ photo: Data, of profile: SavedProfile) async throws {
        guard let picture = await Task.detached(operation: { ProfilePhoto.prepare(photo) }).value else {
            throw ProfileChangeError.unreadablePicture
        }
        if AppState.samples == nil {
            try await client(for: profile).setProfilePicture(picture)
        }
        newPictures[profile.id] = picture
    }

    /// Says where a profile's library is now, after checking that it's the same one.
    /// Everyone here who uses that library moves along.
    func setAddress(_ value: String, for profile: SavedProfile) async throws {
        let candidates = JellyfinURL.serverCandidates(from: value)
        guard !candidates.isEmpty else { throw JellyfinClientError.invalidServerURL }
        guard let server = await knownServer(for: profile.session) else { throw ProfileChangeError.unknownLibrary }
        guard AppState.samples == nil else {
            try move(server, to: candidates[0])
            return
        }
        if let address = await locator.preferredReachable(candidates, serverID: server.id) {
            try move(server, to: address)
            return
        }
        try Task.checkCancellation()
        let other = try? await locator.identify(anyOf: candidates)
        throw other == nil ? ProfileChangeError.noAnswer : ProfileChangeError.anotherLibrary
    }

    private func move(_ server: SavedServer, to address: URL) throws {
        let moved = savedProfiles.filter { servers.server(for: $0.session)?.id == server.id }
        if AppState.samples == nil {
            try credentialStore.setAddress(address, forProfiles: Set(moved.map(\.id)))
            savedProfiles = try credentialStore.loadProfiles()
        }
        servers.noticed(DiscoveredServer(id: server.id, name: server.name, address: address, version: nil))
        if let session, moved.contains(where: { isCurrent($0.session) }) {
            self.session = session.using(address)
            isElsewhere = false
        }
    }

    /// Someone else's profile may have been saved at an address where another server answers by now.
    private func client(for profile: SavedProfile) async throws -> JellyfinClient {
        if isCurrent(profile.session), let client { return client }
        guard let server = await knownServer(for: profile.session),
              let address = await locator.firstReachable(
                Self.addresses(of: server, for: profile.session), serverID: server.id
              ) else {
            try Task.checkCancellation()
            throw JellyfinClientError.transport("The profile's server didn't answer.")
        }
        return makeClient(profile.session.using(address))
    }

    /// Returns text to show when a profile couldn't be changed, or `nil` when nothing should be shown.
    func presentableMessage(for error: Error, changing profile: SavedProfile) -> String? {
        if let error = error as? ProfileChangeError {
            return error.errorDescription
        }
        // The usual answer would end the sign-in of whoever is watching.
        if error as? JellyfinClientError == .unauthorized, !isCurrent(profile.session) {
            return ProfileChangeError.signInEnded.errorDescription
        }
        return presentableMessage(for: error)
    }

    var client: JellyfinClient? {
        session.map { makeClient(isElsewhere ? $0.withoutAccess : $0) }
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
        let discoveredServer = try await locator.identify(serverURL)
        guard !discoveredServer.isTooOld else { throw JellyfinClientError.serverTooOld }
        let newSession = try await JellyfinClient.signIn(
            serverURL: discoveredServer.address,
            username: username,
            password: password,
            deviceID: deviceIdentifier()
        )
        try Task.checkCancellation()
        try completeSignIn(newSession, server: discoveredServer)
    }

    /// Accepts an invitation: signs in with it, and keeps the password that the person chose.
    func join(_ invitation: Invitation, choosing password: String) async throws {
        if let samples = AppState.samples {
            completeSampleSignIn(try await samples.signIn(username: invitation.username, isAddingProfile: session != nil))
            return
        }
        let joined = try await locator.join(invitation, choosing: password, deviceID: deviceIdentifier())
        try completeSignIn(joined.session, server: joined.server)
        // Joining at home shouldn't mean typing the other address later.
        if JellyfinURL.isHomeOnly(joined.server.address), let server,
           let away = invitation.addresses.first(where: { !JellyfinURL.isHomeOnly($0) }) {
            servers.setAwayAddress(away, for: server)
        }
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

    /// Signs in the device that shows this code, as the person who's signed in here.
    func approveDevice(code: String) async throws {
        if let samples = AppState.samples {
            guard code == samples.quickConnectRequest.code else { throw DeviceApprovalError.unknownCode }
            return
        }
        try await client?.approveDevice(code: code)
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
            if try await isApproved(secret, at: serverURL) {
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

    /// The connection may drop for a moment, for example while someone approves the code in a browser on this device.
    func isApproved(
        _ secret: String,
        at serverURL: URL,
        with urlSession: URLSession? = nil
    ) async throws -> Bool {
        do {
            return try await JellyfinClient.quickConnectIsAuthorized(
                at: serverURL,
                secret: secret,
                deviceID: deviceIdentifier(),
                urlSession: urlSession
            )
        } catch JellyfinClientError.transport, JellyfinClientError.notConnected {
            return false
        }
    }

    /// Returns text to show for a failed request, or `nil` when nothing should be shown.
    ///
    /// Stopped requests (for example, after leaving a screen) are not failures. When the
    /// server rejects the saved sign-in, the session ends once the server confirms it.
    func presentableMessage(for error: Error) -> String? {
        if UserFacingError.isCancellation(error) {
            return nil
        }
        if let clientError = error as? JellyfinClientError,
           clientError == .unauthorized,
           session != nil {
            if isElsewhere {
                return Self.elsewhereMessage
            }
            if AppState.samples != nil {
                expireSession()
                return nil
            }
            confirmSignInEnded()
            return UserFacingError.message(for: JellyfinClientError.requestFailed(401))
        }
        return UserFacingError.message(for: error)
    }

    /// Keeps the profile that was used last.
    func finishChoosingProfile() {
        guard isChoosingProfile else { return }
        isChoosingProfile = false
        errorMessage = nil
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
        let wasCurrent = isCurrent(profile.session)
        if AppState.samples != nil {
            savedProfiles.removeAll { $0.id == profile.id }
            if wasCurrent {
                session = savedProfiles.first?.session
            }
        } else {
            let next = try credentialStore.remove(profile.id)
            if wasCurrent {
                session = next
            }
            endOnServer([profile.session])
            Task { await ArtworkCache.shared.removePictures(forProfile: profile.id) }
            savedProfiles = try credentialStore.loadProfiles()
        }
        recentSearches.removeSearches(forProfile: profile.id)
        newPictures[profile.id] = nil
        // Whoever is watching goes on when someone else's profile is removed.
        if wasCurrent {
            didChange()
        }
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
        let newSession = newSession.at(server)
        try credentialStore.save(newSession, serverName: server.name)
        session = newSession
        savedProfiles = try credentialStore.loadProfiles()
        servers.remember(server)
        didChange()
    }

    private func completeSampleSignIn(_ newSession: JellyfinSession) {
        guard let samples = AppState.samples else { return }
        session = newSession
        servers.remember(samples.server)
        savedProfiles = samples.profiles(savedProfiles, afterSigningInTo: newSession)
        didChange()
    }

    /// One rejected request isn't enough to sign someone out, because a server that's starting,
    /// or something in front of it, can answer the same way.
    private func confirmSignInEnded() {
        guard signInCheck == nil, let session, let client else { return }
        signInCheck = Task {
            defer { signInCheck = nil }
            do {
                try await client.checkSignIn()
            } catch JellyfinClientError.unauthorized {
                // Someone else's server rejects the sign-in too, but that doesn't end it.
                if let server, await locator.isAnotherServer(at: session.address, serverID: server.id) {
                    isElsewhere = isCurrent(session)
                    return
                }
                guard self.session == session else { return }
                expireSession()
            } catch {
                Diagnostics.record("Checking the sign-in", in: .network, error: error)
            }
        }
    }

    /// Ends a session the server no longer accepts, with a plain explanation. Returns to sign-in, or to the other profiles.
    private func expireSession() {
        guard let expiredSession = session else { return }
        let profileID = SavedProfile.identifier(for: expiredSession)
        recentSearches.removeSearches(forProfile: profileID)
        Task { await ArtworkCache.shared.removePictures(forProfile: profileID) }
        if AppState.samples != nil {
            session = nil
            didChange()
            errorMessage = Self.sessionExpiredMessage
            savedProfiles.removeAll { $0.id == profileID }
            return
        }
        do {
            session = try credentialStore.remove(profileID)
            savedProfiles = try credentialStore.loadProfiles()
            didChange()
            isChoosingProfile = session != nil
            errorMessage = Self.sessionExpiredMessage
        } catch {
            session = nil
            didChange()
            // The person still lands on sign-in. If the rejected sign-in couldn't be removed,
            // the next launch is rejected the same way and returns here, so explain the
            // stored sign-in problem rather than hiding it.
            errorMessage = UserFacingError.message(for: error)
        }
    }

    private func didChange() {
        errorMessage = nil
        isChoosingProfile = false
        isElsewhere = false
        revision += 1
        onChange()
    }

    /// Signing out on this device never waits for the server, which may be turned off or out of reach.
    private func endOnServer(_ sessions: [JellyfinSession]) {
        guard AppState.samples == nil else { return }
        for session in sessions {
            let client = makeClient(session)
            let serverID = servers.server(for: session)?.id
            Task {
                // Another server that uses the same address here mustn't learn about the sign-in.
                if session.address.scheme == "http", let serverID,
                   await locator.isAnotherServer(at: session.address, serverID: serverID) { return }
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

enum AwayAddressError: LocalizedError {
    case noAnswer

    var errorDescription: String? {
        "Your library didn't answer at that address. Check the spelling, and that your library can be reached from outside your home."
    }
}
