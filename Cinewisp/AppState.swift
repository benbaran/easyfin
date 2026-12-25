import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppState {
    static let isUITesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
    static let isDemoMode = ProcessInfo.processInfo.arguments.contains("-demo-mode")
    static let isFixtureMode = isUITesting || isDemoMode
    static let isUITestingSignedIn = ProcessInfo.processInfo.arguments.contains("-ui-testing-signed-in")
    static let isUITestingLoginFailure = ProcessInfo.processInfo.arguments.contains("-ui-testing-login-failure")
    static let isUITestingIncompleteSetup = ProcessInfo.processInfo.arguments.contains("-ui-testing-incomplete-setup")
    static let isUITestingLibrariesFailure = ProcessInfo.processInfo.arguments.contains("-ui-testing-libraries-failure")
    static let isUITestingNoLibraries = ProcessInfo.processInfo.arguments.contains("-ui-testing-no-libraries")
    static let isUITestingSessionExpired = ProcessInfo.processInfo.arguments.contains("-ui-testing-session-expired")
    static let isUITestingSlowDiscovery = ProcessInfo.processInfo.arguments.contains("-ui-testing-slow-discovery")
    static let isUITestingNoLocalDiscovery = ProcessInfo.processInfo.arguments.contains("-ui-testing-no-local-discovery")
    static let isUITestingServerUnavailable = ProcessInfo.processInfo.arguments.contains("-ui-testing-server-unavailable")
    static let isUITestingKeepSavedServers = ProcessInfo.processInfo.arguments.contains("-ui-testing-keep-saved-servers")
    static let isUITestingDiscoveryFailure = ProcessInfo.processInfo.arguments.contains("-ui-testing-discovery-failure")
    static let isUITestingPlaybackFailure = ProcessInfo.processInfo.arguments.contains("-ui-testing-playback-failure")
    static let isUITestingLargeLibrary = ProcessInfo.processInfo.arguments.contains("-ui-testing-large-library")
    /// Smaller in tests so a short list still needs several pages.
    static let itemPageSize = isUITestingLargeLibrary ? 12 : ItemPages.defaultPageSize
    static let isUITestingSlowProfileAuthentication =
        ProcessInfo.processInfo.arguments.contains("-ui-testing-slow-profile-authentication")
    /// Long enough for a slow test machine to act while sign-in is still pending.
    private static let slowProfileAuthenticationSeconds = 12
    static let sessionExpiredMessage = "For your security, you've been signed out. Sign in again to keep watching."

    private(set) var session: JellyfinSession?
    private(set) var profileRevision = 0
    private(set) var isRestoringSession = true
    private(set) var libraries: [JellyfinItem] = []
    /// True once libraries have loaded successfully, so an empty list means "nothing here" rather than "still loading".
    private(set) var hasLoadedLibraries = false
    /// Why libraries couldn't load. Kept separate from other Home rows so their results can't hide it.
    private(set) var librariesErrorMessage: String?
    /// A non-blocking note shown on Home when some rows (like Continue Watching) couldn't load.
    private(set) var homeNoticeMessage: String?
    private(set) var resumeItems: [JellyfinItem] = []
    private(set) var nextUpItems: [JellyfinItem] = []
    private(set) var latestItems: [JellyfinItem] = []
    private(set) var recommendedItems: [JellyfinItem] = []
    private(set) var featuredCollections: [JellyfinItem] = []
    private(set) var playlists: [JellyfinItem] = []
    private(set) var savedProfiles: [SavedProfile] = []
    /// What's playing now. Music continues here after its screen closes.
    private(set) var playback: PlaybackController?
    private(set) var isPlayerPresented = false
    private(set) var savedServers: [SavedServer] = []
    private(set) var discoveredServers: [DiscoveredServer] = []
    private(set) var isDiscoveringServers = false
    private(set) var automaticDiscoveryServer: DiscoveredServer?
    var errorMessage: String?

    private let credentialStore: CredentialStore
    private let makeClient: @MainActor (JellyfinSession) -> JellyfinClient
    private let savedServerStore: SavedServerStore
    private let serverDiscovery = ServerDiscovery()
    private var fixturePlaylistItems: [String: [JellyfinItem]] = [:]
    private var fixtureLibraryFailuresRemaining = AppState.isUITestingLibrariesFailure ? 1 : 0
    private var isFixtureSessionExpiryPending = AppState.isUITestingSessionExpired
    private let fixtureDiscoveryGate = AsyncStream<Void>.makeStream()
    private var loadGeneration = RequestGeneration()
#if os(tvOS)
    private let topShelfStore = TopShelfStore()
#endif

    /// The parameters let tests supply their own storage and server.
    init(
        credentialStore: CredentialStore = CredentialStore(),
        defaults: UserDefaults = .standard,
        makeClient: @escaping @MainActor (JellyfinSession) -> JellyfinClient = { JellyfinClient(session: $0) }
    ) {
        self.credentialStore = credentialStore
        self.makeClient = makeClient
        if Self.isFixtureMode {
            let suiteName = Self.isUITesting ? "easyfin.ui-tests.saved-servers" : "easyfin.demo.saved-servers"
            guard let defaults = UserDefaults(suiteName: suiteName) else {
                preconditionFailure("Unable to create isolated fixture preferences.")
            }
            if Self.isUITesting && !Self.isUITestingKeepSavedServers {
                defaults.removePersistentDomain(forName: suiteName)
            }
            savedServerStore = SavedServerStore(defaults: defaults)
            discoveredServers = [Self.uiTestServer]
        } else {
            savedServerStore = SavedServerStore(defaults: defaults)
            do {
                session = try credentialStore.load()
                savedProfiles = try credentialStore.loadProfiles()
            } catch {
                errorMessage = UserFacingError.message(for: error)
            }
        }
        savedServers = savedServerStore.load()
        isRestoringSession = false
        if Self.isUITesting && Self.isUITestingSignedIn {
            completeFixtureSignIn(JellyfinSession(
                serverURL: Self.uiTestServer.address,
                accessToken: "ui-test-token",
                userID: "ui-test-user",
                username: "Quick Connect User"
            ))
        }
    }

    var client: JellyfinClient? {
        session.map(makeClient)
    }

    func signIn(server: String, username: String, password: String) async throws {
        if Self.isFixtureMode {
            if Self.isUITestingSlowProfileAuthentication, session != nil {
                try await Task.sleep(for: .seconds(Self.slowProfileAuthenticationSeconds))
            }
            try Task.checkCancellation()
            if Self.isUITestingLoginFailure {
                throw JellyfinClientError.unauthorized
            }
            completeFixtureSignIn(JellyfinSession(
                serverURL: Self.uiTestServer.address,
                accessToken: "ui-test-token",
                userID: "ui-test-user",
                username: username
            ))
            errorMessage = nil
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

    func discoverServers(automatic: Bool = false) async {
        if isDiscoveringServers { return }
        isDiscoveringServers = true
        automaticDiscoveryServer = nil
        defer { isDiscoveringServers = false }

        discoveredServers = merge(await validatedSavedServers(), into: [])

        do {
            try Task.checkCancellation()
            let localServers = try await discoverLocalServers()
            try Task.checkCancellation()
            for server in localServers {
                savedServerStore.rememberDiscovered(server)
            }
            savedServers = savedServerStore.load()
            discoveredServers = merge(localServers, into: discoveredServers)
            if discoveredServers.isEmpty {
                automaticDiscoveryServer = nil
                if !automatic {
                    errorMessage = "No media server answered. Confirm the server and this device are on the same Wi-Fi. " +
                        "You can still enter the server address manually."
                }
            } else {
                automaticDiscoveryServer = automatic && discoveredServers.count == 1
                    ? discoveredServers.first
                    : nil
                if !automatic { errorMessage = nil }
            }
        } catch is CancellationError {
            return
        } catch {
            automaticDiscoveryServer = automatic && discoveredServers.count == 1
                ? discoveredServers.first
                : nil
            if !automatic {
                errorMessage = discoveredServers.isEmpty
                    ? "Automatic discovery isn't available here. \(UserFacingError.message(for: error)) " +
                        "Enter the server address manually to continue."
                    : nil
            }
        }
    }

    private func validatedSavedServers() async -> [DiscoveredServer] {
        if Self.isFixtureMode {
            guard !Self.isUITestingServerUnavailable else { return [] }
            return savedServers.map {
                DiscoveredServer(id: $0.id, name: $0.name, address: $0.address, version: nil)
            }
        }
        return await withTaskGroup(of: DiscoveredServer?.self, returning: [DiscoveredServer].self) { group in
            var iterator = savedServers.makeIterator()
            func addNext() {
                guard !Task.isCancelled, let savedServer = iterator.next() else { return }
                group.addTask {
                    try? await JellyfinClient.validateServer(at: savedServer.address)
                }
            }
            for _ in 0..<8 { addNext() }
            var candidates: [DiscoveredServer] = []
            for await server in group {
                if let server { candidates.append(server) }
                addNext()
            }
            return candidates
        }
    }

    private func discoverLocalServers() async throws -> [DiscoveredServer] {
        guard Self.isFixtureMode else { return try await serverDiscovery.discover() }
        if Self.isUITestingSlowDiscovery {
            var events = fixtureDiscoveryGate.stream.makeAsyncIterator()
            _ = await events.next()
            try Task.checkCancellation()
        }
        if Self.isUITestingDiscoveryFailure {
            throw JellyfinClientError.transport("Fixture discovery failure")
        }
        return Self.isUITestingNoLocalDiscovery || Self.isUITestingServerUnavailable ? [] : [Self.uiTestServer]
    }

    func finishFixtureDiscoveryAfterManualEntry() {
        guard Self.isFixtureMode, Self.isUITestingSlowDiscovery else { return }
        fixtureDiscoveryGate.continuation.yield(())
        fixtureDiscoveryGate.continuation.finish()
    }

    func resolveServer(_ value: String) async throws -> DiscoveredServer {
        if Self.isFixtureMode {
            if Self.isUITestingIncompleteSetup {
                throw JellyfinClientError.startupWizardIncomplete
            }
            return Self.uiTestServer
        }
        let candidates = JellyfinURL.serverCandidates(from: value)
        guard !candidates.isEmpty else {
            throw JellyfinClientError.invalidServerURL
        }
        var lastError: Error = JellyfinClientError.invalidServerURL
        for candidate in candidates {
            do {
                let server = try await JellyfinClient.validateServer(at: candidate)
                discoveredServers = merge([server], into: discoveredServers)
                errorMessage = nil
                return server
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    func beginQuickConnect(at serverURL: URL) async throws -> QuickConnectRequest {
        if Self.isFixtureMode {
            return QuickConnectRequest(code: "123456", secret: "ui-test-secret")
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
        if Self.isFixtureMode {
            let delay = Self.isUITestingSlowProfileAuthentication && session != nil
                ? Self.slowProfileAuthenticationSeconds : 1
            try await Task.sleep(for: .seconds(delay))
            try Task.checkCancellation()
            completeFixtureSignIn(JellyfinSession(
                serverURL: serverURL,
                accessToken: "ui-test-token",
                userID: "ui-test-user",
                username: "Quick Connect User"
            ))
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

    func loadLibraries(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            if isFixtureSessionExpiryPending {
                isFixtureSessionExpiryPending = false
                recordLibrariesFailure(JellyfinClientError.unauthorized, generation: generation)
                return
            }
            if fixtureLibraryFailuresRemaining > 0 {
                fixtureLibraryFailuresRemaining -= 1
                recordLibrariesFailure(JellyfinClientError.transport("Fixture library failure"), generation: generation)
                return
            }
            guard loadGeneration.isCurrent(generation) else { return }
            libraries = Self.isUITestingNoLibraries ? [] : [Self.uiTestLibrary]
            librariesErrorMessage = nil
            hasLoadedLibraries = true
            return
        }
        guard let client else { return }
        do {
            let result = try await client.libraries()
            guard loadGeneration.isCurrent(generation) else { return }
            libraries = result
            librariesErrorMessage = nil
            hasLoadedLibraries = true
        } catch {
            recordLibrariesFailure(error, generation: generation)
        }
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

    private func recordLibrariesFailure(_ error: Error, generation: UInt64) {
        guard loadGeneration.isCurrent(generation) else { return }
        guard let message = presentableMessage(for: error) else { return }
        librariesErrorMessage = message
    }

    private func recordHomeFailure(_ error: Error, generation: UInt64) {
        guard loadGeneration.isCurrent(generation) else { return }
        guard let message = presentableMessage(for: error) else { return }
        homeNoticeMessage = homeNoticeMessage ?? message
    }

    func loadResumeItems(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            guard loadGeneration.isCurrent(generation) else { return }
            resumeItems = [Self.uiTestResumeItem]
            return
        }
        guard let client else { return }
        do {
            let result = try await client.resumeItems()
            guard loadGeneration.isCurrent(generation) else { return }
            resumeItems = result
        } catch {
            recordHomeFailure(error, generation: generation)
        }
    }

    func loadHome() async {
        let generation = loadGeneration.begin()
        homeNoticeMessage = nil
        async let libraries: Void = loadLibraries(generation: generation)
        async let resume: Void = loadResumeItems(generation: generation)
        async let nextUp: Void = loadNextUpItems(generation: generation)
        async let latest: Void = loadLatestItems(generation: generation)
        async let collections: Void = loadFeaturedCollections(generation: generation)
        async let playlists: Void = loadPlaylists(generation: generation)
        await libraries
        await resume
        await nextUp
        await latest
        await collections
        await playlists
        await loadRecommendations(generation: generation)
#if os(tvOS)
        await updateTopShelf(generation: generation)
#endif
    }

    func loadLatestItems(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            guard loadGeneration.isCurrent(generation) else { return }
            latestItems = [Self.uiTestSeries, Self.uiTestDetailItem]
            return
        }
        guard let client else { return }
        do {
            let result = try await client.latestItems()
            guard loadGeneration.isCurrent(generation) else { return }
            latestItems = result
        } catch {
            recordHomeFailure(error, generation: generation)
        }
    }

    func loadFeaturedCollections(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            guard loadGeneration.isCurrent(generation) else { return }
            featuredCollections = [Self.uiTestCollection]
            return
        }
        guard let client else { return }
        do {
            let result = try await client.featuredCollections()
            guard loadGeneration.isCurrent(generation) else { return }
            featuredCollections = result
        } catch {
            recordHomeFailure(error, generation: generation)
        }
    }

    func loadPlaylists(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            guard loadGeneration.isCurrent(generation) else { return }
            if playlists.isEmpty {
                playlists = [Self.uiTestPlaylist]
            }
            return
        }
        guard let client else { return }
        do {
            let result = try await client.playlists()
            guard loadGeneration.isCurrent(generation) else { return }
            playlists = result
        } catch {
            recordHomeFailure(error, generation: generation)
        }
    }

    func playlistItems(_ playlist: JellyfinItem) async throws -> [JellyfinItem] {
        if Self.isFixtureMode {
            if let items = fixturePlaylistItems[playlist.id] {
                return items
            }
            let items = Self.defaultDemoPlaylistItems()
            fixturePlaylistItems[playlist.id] = items
            return items
        }
        guard let client else { return [] }
        return try await client.playlistItems(playlist.id)
    }

    func createPlaylist(named name: String) async throws {
        if Self.isFixtureMode {
            let playlist = JellyfinItem(
                id: "demo-playlist-\(UUID().uuidString)",
                name: name,
                type: "Playlist",
                overview: nil,
                productionYear: nil,
                runTimeTicks: nil,
                imageTags: nil,
                backdropImageTags: nil,
                userData: nil
            )
            playlists.append(playlist)
            fixturePlaylistItems[playlist.id] = []
        } else {
            guard let client else { return }
            let playlistID = try await client.createPlaylist(name: name)
            playlists.append(try await client.item(id: playlistID))
        }
        playlists.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func renamePlaylist(_ playlist: JellyfinItem, named name: String) async throws {
        if !Self.isFixtureMode {
            guard let client else { return }
            try await client.renamePlaylist(playlist.id, name: name)
        }
        guard let index = playlists.firstIndex(of: playlist) else { return }
        playlists[index] = Self.copy(playlist, name: name)
    }

    func deletePlaylist(_ playlist: JellyfinItem) async throws {
        if !Self.isFixtureMode {
            guard let client else { return }
            try await client.deletePlaylist(playlist.id)
        }
        playlists.removeAll { $0.id == playlist.id }
        fixturePlaylistItems[playlist.id] = nil
    }

    func add(_ item: JellyfinItem, to playlist: JellyfinItem) async throws {
        if Self.isFixtureMode {
            let entry = Self.demoPlaylistEntry(
                item,
                entryID: "demo-playlist-entry-\(UUID().uuidString)"
            )
            var items = fixturePlaylistItems[playlist.id] ?? Self.defaultDemoPlaylistItems()
            items.append(entry)
            fixturePlaylistItems[playlist.id] = items
        } else {
            guard let client else { return }
            try await client.add([item.id], toPlaylist: playlist.id)
        }
        errorMessage = nil
    }

    func remove(_ entry: JellyfinItem, from playlist: JellyfinItem) async throws {
        if Self.isFixtureMode {
            fixturePlaylistItems[playlist.id]?.removeAll { $0.id == entry.id }
        } else {
            guard let client else { return }
            try await client.remove(
                [entry.playlistItemID ?? entry.id],
                fromPlaylist: playlist.id
            )
        }
    }

    func move(
        _ entry: JellyfinItem,
        in playlist: JellyfinItem,
        to index: Int
    ) async throws {
        if Self.isFixtureMode {
            guard var items = fixturePlaylistItems[playlist.id],
                  let currentIndex = items.firstIndex(of: entry) else {
                return
            }
            let moved = items.remove(at: currentIndex)
            items.insert(moved, at: min(max(index, 0), items.count))
            fixturePlaylistItems[playlist.id] = items
        } else {
            guard let client else { return }
            try await client.movePlaylistEntry(
                entry.playlistItemID ?? entry.id,
                in: playlist.id,
                to: index
            )
        }
    }

    func loadRecommendations(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            guard loadGeneration.isCurrent(generation) else { return }
            recommendedItems = [Self.uiTestNextUpItem]
            return
        }
        guard let client,
              let seed = resumeItems.first ?? nextUpItems.first else {
            guard loadGeneration.isCurrent(generation) else { return }
            recommendedItems = []
            return
        }
        do {
            let result = try await client.similarItems(to: seed.id)
                .filter { $0.id != seed.id }
            guard loadGeneration.isCurrent(generation) else { return }
            recommendedItems = result
        } catch {
            guard loadGeneration.isCurrent(generation) else { return }
            recommendedItems = []
            recordHomeFailure(error, generation: generation)
        }
    }

    func demoLibraryItems(parentID: String? = nil) -> [JellyfinItem] {
        switch parentID {
        case Self.uiTestSeries.id:
            return [Self.uiTestSeason]
        case Self.uiTestSeason.id:
            return [Self.uiTestNextUpItem]
        default:
            if Self.isUITestingLargeLibrary {
                return (1...30).map { Self.copy(Self.uiTestDetailItem, name: String(format: "Movie %02d", $0), id: "demo-large-\($0)") }
            }
            return [Self.uiTestDetailItem, Self.uiTestNextUpItem, Self.uiTestCollection]
        }
    }

    static func demoPage(of items: [JellyfinItem], startIndex: Int, limit: Int) -> ItemsResponse {
        ItemsResponse(items: Array(items.dropFirst(startIndex).prefix(limit)), totalRecordCount: items.count)
    }

    func demoSearch(_ term: String, group: SearchGroup, startIndex: Int, limit: Int) -> ItemsResponse {
        let items = [
            Self.uiTestDetailItem, Self.uiTestSeries, Self.uiTestNextUpItem, Self.demoFollowingEpisode,
            Self.uiTestCollection, Self.demoMusicArtist, Self.demoMusicAlbum
        ] + Self.demoMusicTracks
        let matches = items.filter {
            group.itemTypes.contains($0.type ?? "") && $0.name.localizedCaseInsensitiveContains(term)
        }
        return Self.demoPage(of: matches, startIndex: startIndex, limit: limit)
    }

    func demoMusicArtists() -> [JellyfinItem] {
        [Self.demoMusicArtist]
    }

    func demoMusicAlbums(artistID: String?) -> [JellyfinItem] {
        artistID == nil || artistID == Self.demoMusicArtist.id ? [Self.demoMusicAlbum] : []
    }

    func demoMusicSongs(albumID: String?) -> [JellyfinItem] {
        albumID == nil || albumID == Self.demoMusicAlbum.id ? Self.demoMusicTracks : []
    }

    func demoFilterOptions() -> LibraryFilterOptions {
        LibraryFilterOptions(
            genres: ["Adventure", "Drama", "Family"],
            studios: ["\(ClientIdentity.applicationName) Studios"],
            years: [2025, 2024]
        )
    }

    static func demoEpisode(after item: JellyfinItem) -> JellyfinItem? {
        item.id == uiTestNextUpItem.id ? demoFollowingEpisode : nil
    }

    func demoDetail(for item: JellyfinItem) -> JellyfinItem {
        if item.id == Self.uiTestResumeItem.id {
            return Self.uiTestDetailItem
        }
        return item
    }

    func loadNextUpItems(generation: UInt64? = nil) async {
        let generation = generation ?? loadGeneration.current
        if Self.isFixtureMode {
            guard loadGeneration.isCurrent(generation) else { return }
            nextUpItems = [Self.uiTestNextUpItem]
            return
        }
        guard let client else { return }
        do {
            let result = try await client.nextUpItems()
            guard loadGeneration.isCurrent(generation) else { return }
            nextUpItems = result
        } catch {
            recordHomeFailure(error, generation: generation)
        }
    }

    func signOut() {
        _ = loadGeneration.begin()
        do {
            let endedSessions = savedProfiles.map(\.session)
            try credentialStore.delete()
            endOnServer(endedSessions)
            Task { await ArtworkCache.shared.removeAll() }
            session = nil
            savedProfiles = []
            clearHomeData()
#if os(tvOS)
            topShelfStore.clear()
#endif
            profileRevision += 1
            errorMessage = nil
        } catch {
            errorMessage = UserFacingError.message(for: error)
        }
    }

    func switchProfile(_ profile: SavedProfile) async throws {
        _ = loadGeneration.begin()
        if Self.isFixtureMode {
            guard savedProfiles.contains(profile) else { return }
            session = profile.session
        } else {
            guard let newSession = try credentialStore.activate(profile.id) else { return }
            session = newSession
            savedProfiles = try credentialStore.loadProfiles()
        }
        profileRevision += 1
        clearHomeData()
        errorMessage = nil
        await loadHome()
    }

    func removeProfile(_ profile: SavedProfile) throws {
        _ = loadGeneration.begin()
        if Self.isFixtureMode {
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
        profileRevision += 1
        clearHomeData()
        errorMessage = nil
#if os(tvOS)
        if session == nil {
            topShelfStore.clear()
        } else {
            Task { await loadHome() }
        }
#endif
    }

    /// Signing out on this device never waits for the server, which may be turned off or out of reach.
    private func endOnServer(_ sessions: [JellyfinSession]) {
        guard !Self.isFixtureMode else { return }
        for session in sessions {
            let client = makeClient(session)
            Task {
                try? await client.signOut()
            }
        }
    }

    func open(_ url: URL) async {
        guard let deepLink = TopShelfDeepLink.parse(url) else {
            return
        }
        if let profile = savedProfiles.first(where: { $0.id == deepLink.profileID }),
           deepLink.profileID != session.map({ SavedProfile.identifier(for: $0) }) {
            do {
                try await switchProfile(profile)
            } catch {
                errorMessage = UserFacingError.message(for: error)
                return
            }
        }
        guard let activeClient = self.client else { return }
        do {
            let item = AppState.isFixtureMode
                ? demoPlaybackItem(id: deepLink.itemID)
                : try await activeClient.item(id: deepLink.itemID)
            play(item)
            errorMessage = nil
        } catch {
            errorMessage = "That video isn't available right now. Open it from Home instead."
        }
    }

    func play(_ item: JellyfinItem, queue: [JellyfinItem] = []) {
        guard let client else { return }
        playback?.stop()
        playback = PlaybackController(
            client: client,
            item: item,
            queue: queue,
            presentableMessage: { [weak self] in self?.presentableMessage(for: $0) }
        )
        isPlayerPresented = true
    }

    /// Music that's playing while its full screen is closed.
    var minimizedMusic: PlaybackController? {
        guard !isPlayerPresented, let playback, playback.isMusic else { return nil }
        return playback
    }

    func showPlayer() {
        isPlayerPresented = playback != nil
    }

    func closePlayer() {
        isPlayerPresented = false
#if os(iOS)
        if let playback, playback.isMusic, playback.errorMessage == nil { return }
#endif
        stopPlayback()
        let generation = loadGeneration.begin()
        Task {
            await loadResumeItems(generation: generation)
            await loadNextUpItems(generation: generation)
        }
    }

    func stopPlayback() {
        playback?.stop()
        playback = nil
        isPlayerPresented = false
    }

    func forget(_ server: SavedServer) {
        savedServerStore.forget(server)
        savedServers = savedServerStore.load()
    }

    private func completeSignIn(
        _ newSession: JellyfinSession,
        server: DiscoveredServer
    ) throws {
        _ = loadGeneration.begin()
        try credentialStore.save(newSession, serverName: server.name)
        stopPlayback()
        session = newSession
        savedProfiles = try credentialStore.loadProfiles()
        profileRevision += 1
        savedServerStore.remember(server)
        savedServers = savedServerStore.load()
        errorMessage = nil
    }

    /// Ends a session the server no longer accepts and returns to sign-in with a plain explanation.
    private func expireSession() {
        guard let expiredSession = session else { return }
        _ = loadGeneration.begin()
        let profileID = SavedProfile.identifier(for: expiredSession)
        session = nil
        clearHomeData()
#if os(tvOS)
        topShelfStore.clear()
#endif
        profileRevision += 1
        Task { await ArtworkCache.shared.removePictures(forProfile: profileID) }
        errorMessage = Self.sessionExpiredMessage
        if Self.isFixtureMode {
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

    private func completeFixtureSignIn(_ newSession: JellyfinSession) {
        _ = loadGeneration.begin()
        stopPlayback()
        session = newSession
        errorMessage = nil
        profileRevision += 1
        let profile = SavedProfile(serverName: Self.uiTestServer.name, session: newSession)
        savedProfiles.removeAll { $0.id == profile.id }
        savedProfiles.insert(profile, at: 0)
        if savedProfiles.count == 1 {
            savedProfiles.append(SavedProfile(
                serverName: Self.uiTestServer.name,
                session: JellyfinSession(
                    serverURL: Self.uiTestServer.address,
                    accessToken: "ui-test-kids-token",
                    userID: "ui-test-kids-user",
                    username: "Kids"
                )
            ))
        }
    }

    private func clearHomeData() {
        stopPlayback()
        libraries = []
        hasLoadedLibraries = false
        librariesErrorMessage = nil
        homeNoticeMessage = nil
        resumeItems = []
        nextUpItems = []
        latestItems = []
        recommendedItems = []
        featuredCollections = []
        playlists = []
    }

    private func demoPlaybackItem(id: String) -> JellyfinItem {
        [Self.uiTestResumeItem, Self.uiTestNextUpItem]
            .first { $0.id == id } ?? Self.uiTestDetailItem
    }

#if os(tvOS)
    private func updateTopShelf(generation: UInt64) async {
        guard let session else {
            guard loadGeneration.isCurrent(generation) else { return }
            topShelfStore.clear()
            return
        }
        guard loadGeneration.isCurrent(generation) else { return }
        let profileID = SavedProfile.identifier(for: session)
        let snapshot = TopShelfSnapshot(
            profileID: profileID,
            continueWatching: await topShelfEntries(from: resumeItems.prefix(8)),
            nextUp: await topShelfEntries(from: nextUpItems.prefix(8))
        )
        guard loadGeneration.isCurrent(generation) else { return }
        topShelfStore.save(snapshot)
    }

    private func topShelfEntries<T: Collection>(
        from items: T
    ) async -> [TopShelfEntry] where T.Element == JellyfinItem {
        var entries: [TopShelfEntry] = []
        for item in items {
            var imageFileName: String?
            if !AppState.isFixtureMode,
               let client,
               let data = try? await client.imageData(for: item, type: "Backdrop", maxWidth: 1_920) {
                imageFileName = topShelfStore.cacheImage(data, for: item.id)
            }
            entries.append(TopShelfEntry(
                id: item.id,
                title: item.name,
                subtitle: item.episodeLabel ?? item.remainingDuration,
                imageFileName: imageFileName
            ))
        }
        return entries
    }

#endif

    private func deviceIdentifier() -> String {
        if let identifier = UserDefaults.standard.string(forKey: "easyfin.deviceIdentifier") {
            return identifier
        }
        let identifier = UUID().uuidString
        UserDefaults.standard.set(identifier, forKey: "easyfin.deviceIdentifier")
        return identifier
    }

    private func merge(
        _ newServers: [DiscoveredServer],
        into existingServers: [DiscoveredServer]
    ) -> [DiscoveredServer] {
        var servers = Dictionary(uniqueKeysWithValues: existingServers.map { ($0.id, $0) })
        for server in newServers {
            servers[server.id] = server
        }
        return servers.values.sorted { lhs, rhs in
            let lhsIndex = savedServers.firstIndex(where: { $0.id == lhs.id })
            let rhsIndex = savedServers.firstIndex(where: { $0.id == rhs.id })
            if let lhsIndex, let rhsIndex {
                return lhsIndex < rhsIndex
            }
            if lhsIndex != nil { return true }
            if rhsIndex != nil { return false }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private static let uiTestServer = DiscoveredServer(
        id: "demo-server",
        name: "Home Theater",
        address: {
            guard let url = URL(string: "http://jellyfin.test:8096") else {
                preconditionFailure("The UI test server URL must be valid.")
            }
            return url
        }(),
        version: "12.4.0"
    )

    private static let uiTestResumeItem = JellyfinItem(
        id: "demo-movie",
        name: "The Great Adventure",
        type: "Movie",
        overview: "A sample movie for UI verification.",
        productionYear: 2025,
        seriesName: nil,
        parentIndexNumber: nil,
        indexNumber: nil,
        runTimeTicks: 10_800_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 3_600_000_000,
            played: false,
            playedPercentage: 33.3
        )
    )

    private static let uiTestLibrary = JellyfinItem(
        id: "demo-library",
        name: "Movies",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let demoMusicArtist = JellyfinItem(
        id: "demo-artist",
        name: "The Northlights",
        type: "MusicArtist",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let demoMusicAlbum = JellyfinItem(
        id: "demo-album",
        name: "Morning Roads",
        type: "MusicAlbum",
        overview: nil,
        productionYear: 2025,
        artists: ["The Northlights"],
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let demoMusicTracks = [
        JellyfinItem(
            id: "demo-song-1", name: "First Light", type: "Audio", overview: nil,
            productionYear: 2025, indexNumber: 1, artists: ["The Northlights"],
            album: "Morning Roads", runTimeTicks: 1_800_000_000,
            imageTags: nil, backdropImageTags: nil, userData: nil
        ),
        JellyfinItem(
            id: "demo-song-2", name: "Open Sky", type: "Audio", overview: nil,
            productionYear: 2025, indexNumber: 2, artists: ["The Northlights"],
            album: "Morning Roads", runTimeTicks: 2_100_000_000,
            imageTags: nil, backdropImageTags: nil, userData: nil
        )
    ]

    private static let uiTestNextUpItem = JellyfinItem(
        id: "demo-episode",
        name: "A New Beginning",
        type: "Episode",
        overview: "The next episode is ready.",
        productionYear: 2025,
        seriesName: "The Great Story",
        parentIndexNumber: 2,
        indexNumber: 4,
        runTimeTicks: 27_000_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 0,
            played: false,
            playedPercentage: 0
        )
    )

    private static let demoFollowingEpisode = JellyfinItem(
        id: "demo-episode-2",
        name: "The Road Ahead",
        type: "Episode",
        overview: "The story continues.",
        productionYear: 2025,
        seriesName: "The Great Story",
        parentIndexNumber: 2,
        indexNumber: 5,
        runTimeTicks: 27_000_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let uiTestSeries = JellyfinItem(
        id: "demo-series",
        name: "The Great Story",
        type: "Series",
        overview: "A sample show for UI verification.",
        productionYear: 2025,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let uiTestSeason = JellyfinItem(
        id: "demo-season",
        name: "Season 2",
        type: "Season",
        overview: nil,
        productionYear: 2025,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static let uiTestCollection = JellyfinItem(
        id: "demo-collection",
        name: "Family Favorites",
        type: "BoxSet",
        overview: "A demo collection.",
        productionYear: 2025,
        genres: ["Family"],
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 0,
            played: false,
            playedPercentage: 0,
            isFavorite: true
        )
    )

    private static let uiTestPlaylist = JellyfinItem(
        id: "demo-playlist",
        name: "Family Night",
        type: "Playlist",
        overview: "A demo playlist of family favorites.",
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    private static func demoPlaylistEntry(
        _ item: JellyfinItem,
        entryID: String
    ) -> JellyfinItem {
        JellyfinItem(
            id: item.id,
            name: item.name,
            type: item.type,
            overview: item.overview,
            productionYear: item.productionYear,
            seriesName: item.seriesName,
            parentIndexNumber: item.parentIndexNumber,
            indexNumber: item.indexNumber,
            seriesID: item.seriesID,
            artists: item.artists,
            album: item.album,
            officialRating: item.officialRating,
            communityRating: item.communityRating,
            genres: item.genres,
            studios: item.studios,
            people: item.people,
            runTimeTicks: item.runTimeTicks,
            imageTags: item.imageTags,
            backdropImageTags: item.backdropImageTags,
            userData: item.userData,
            playlistItemID: entryID
        )
    }

    private static func defaultDemoPlaylistItems() -> [JellyfinItem] {
        [
            demoPlaylistEntry(uiTestDetailItem, entryID: "demo-playlist-entry-movie"),
            demoPlaylistEntry(uiTestNextUpItem, entryID: "demo-playlist-entry-episode")
        ]
    }

    private static func copy(_ item: JellyfinItem, name: String, id: String? = nil) -> JellyfinItem {
        JellyfinItem(
            id: id ?? item.id,
            name: name,
            type: item.type,
            overview: item.overview,
            productionYear: item.productionYear,
            seriesName: item.seriesName,
            parentIndexNumber: item.parentIndexNumber,
            indexNumber: item.indexNumber,
            seriesID: item.seriesID,
            artists: item.artists,
            album: item.album,
            officialRating: item.officialRating,
            communityRating: item.communityRating,
            genres: item.genres,
            studios: item.studios,
            people: item.people,
            runTimeTicks: item.runTimeTicks,
            imageTags: item.imageTags,
            backdropImageTags: item.backdropImageTags,
            userData: item.userData,
            playlistItemID: item.playlistItemID
        )
    }

    private static let uiTestDetailItem = JellyfinItem(
        id: "demo-movie",
        name: "The Great Adventure",
        type: "Movie",
        overview: "A warm, sweeping adventure about finding the way home through an unfamiliar world.",
        productionYear: 2025,
        officialRating: "PG",
        communityRating: 8.7,
        genres: ["Adventure", "Family"],
        studios: [
            JellyfinStudio(id: "demo-studio", name: "\(ClientIdentity.applicationName) Studios")
        ],
        people: [
            JellyfinPerson(
                id: "demo-person-1",
                name: "Avery Stone",
                role: "Sam",
                type: "Actor",
                primaryImageTag: nil
            ),
            JellyfinPerson(
                id: "demo-person-2",
                name: "Morgan Lee",
                role: "Director",
                type: "Director",
                primaryImageTag: nil
            )
        ],
        runTimeTicks: 10_800_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 3_600_000_000,
            played: false,
            playedPercentage: 33.3,
            isFavorite: true
        )
    )
}
