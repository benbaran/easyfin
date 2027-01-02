import CinewispCore
import Foundation
import Observation

/// Connects the app's parts: who is signed in, what they can browse, and what's playing.
@MainActor
@Observable
final class AppState {
    /// The app as it opens: with the person's own library, or a made-up one in Demo Mode and UI tests.
    static func launch() -> AppState {
#if DEBUG
        if let library = SampleLibrary.requestedAtLaunch() { return library.makeAppState() }
#endif
        return AppState(
            credentialStore: CredentialStore(),
            defaults: .standard,
            locator: ServerLocator(),
            purchaseStore: ApplePurchaseStore(),
            downloadFolder: nil,
            homeStore: .standard,
            savedAnswers: .shared
        )
    }

    /// Stands in for what a made-up library can't do. Always `nil` in released apps.
    let simulation: (any Simulation)?
    let choices: SavedChoices
    let watching: WatchingSettings
    let servers: ServerFinder
    let account: AccountModel
    let playlists: PlaylistsModel
    let home: HomeModel
    let titlePages = TitlePages()
    let pictures: PicturePreparer
    let actions: ItemActions
    let nowPlaying: NowPlaying
    let outsideRequests: OutsideRequests
    let purchases: PurchasesModel
#if !os(tvOS)
    let downloads: DownloadsModel
#endif
#if !os(tvOS)
    let invitations: InvitationsModel
#endif

    /// Storage, the server, and purchases have no default, so a test or Demo Mode can't use the real ones by accident.
    /// - Parameter downloadFolder: `nil` for the app's own.
    init(
        credentialStore: CredentialStore,
        defaults: UserDefaults,
        locator: ServerLocator,
        purchaseStore: any PurchaseStore,
        downloadFolder: URL?,
        homeStore: HomeStore? = nil,
        savedAnswers: SavedAnswers? = nil,
        simulation: (any Simulation)? = nil,
        makeClient: @escaping @MainActor (JellyfinSession) -> JellyfinClient = { JellyfinClient(session: $0) }
    ) {
        self.simulation = simulation
        choices = SavedChoices(defaults: defaults)
        watching = WatchingSettings(store: choices.playback)
        purchases = PurchasesModel(purchaseStore: purchaseStore)
        servers = ServerFinder(defaults: defaults, locator: locator)
        account = AccountModel(
            credentialStore: credentialStore,
            servers: servers,
            recentSearches: RecentSearchesStore(defaults: defaults),
            homeStore: homeStore,
            savedAnswers: savedAnswers,
            locator: locator,
            makeClient: makeClient
        )
        playlists = PlaylistsModel(account: account)
        pictures = PicturePreparer(account: account, filterStore: choices.filters)
        home = HomeModel(
            account: account, playlists: playlists, pictures: pictures, store: homeStore, offersToSystemSearch: simulation == nil
        )
        actions = ItemActions(account: account, home: home)
#if !os(tvOS)
        let downloadStore = downloadFolder.map(DownloadStore.init) ?? .standard
        downloads = DownloadsModel(
            account: account,
            choices: choices,
            store: downloadStore,
            transfers: simulation?.transfers(for: downloadStore) ?? SystemTransfers.following(store: downloadStore)
        )
#endif
#if os(tvOS)
        let localVideos: (any LocalVideos)? = nil
#else
        let localVideos: (any LocalVideos)? = downloads
#endif
        nowPlaying = NowPlaying(
            account: account, home: home, actions: actions, purchases: purchases, choices: choices,
            localVideos: localVideos, simulation: simulation
        )
        outsideRequests = OutsideRequests(account: account, home: home, nowPlaying: nowPlaying)
#if !os(tvOS)
        invitations = InvitationsModel(account: account, defaults: defaults)
#endif
        actions.onChange = { [weak self] in self?.noteChange($0) }
        pictures.canWork = { [weak self] in self?.hasTimeForPictures ?? false }
        account.onChange = { [weak self] in
            guard let self else { return }
            nowPlaying.stopPlayback()
            outsideRequests.clear()
            pictures.clear()
            home.clear()
            titlePages.clear()
            playlists.clear()
            actions.clear()
#if !os(tvOS)
            invitations.clear()
#endif
            // However someone new became the current profile, Home and the widget are theirs now.
            home.loadForNewProfile()
        }
        home.showSavedHome()
    }

    private func noteChange(_ change: ItemChange) {
        titlePages.forget(showing: change.itemID)
#if !os(tvOS)
        downloads.apply(change)
#endif
    }

    var client: JellyfinClient? { account.client }

    /// A video needs the whole connection, and someone saving their battery or data needs both.
    private var hasTimeForPictures: Bool {
        let process = ProcessInfo.processInfo
        let network = NetworkConditions.shared
        return nowPlaying.playback?.isMusic != false && AppActivity.isInFront
            && !process.isLowPowerModeEnabled && [.nominal, .fair].contains(process.thermalState)
            && !network.isOffline && !network.isDataLimited
    }

    /// Returns text to show for a failed request, or `nil` when nothing should be shown.
    func handleFailure(_ error: Error) -> String? {
        account.handleFailure(error)
    }

    /// Keeps up with the device joining, leaving, and changing networks, for as long as a screen waits for this.
    func followConnection(_ changes: AsyncStream<Void> = NetworkConditions.shared.changes) async {
        for await _ in changes {
            await connectionMayHaveChanged()
        }
    }

    /// The device joined another network, or the app came back. The server may answer somewhere else now.
    func connectionMayHaveChanged() async {
        // The App Store can take long to answer, and the library doesn't wait for it.
        Task { await purchases.loadPrices() }
        // Sample content never moves, and tests decide when to try again.
        guard simulation == nil else { return }
        account.restoreIfNeeded()
        guard account.session != nil else { return }
        let hasMoved = await account.locateServer()
        if hasMoved || home.librariesErrorMessage != nil {
            await home.load()
        } else if !home.isLoading {
            // Someone may have watched something on another device.
            await home.loadProgress()
        }
#if !os(tvOS)
        await downloads.restore()
        await downloads.sync()
#endif
    }

    func searchForServers() async {
        switch await servers.search() {
        case .found:
            account.errorMessage = nil
        case .problem(let message):
            account.errorMessage = message
        case .stopped:
            break
        }
    }

    func switchProfile(_ profile: SavedProfile) async throws {
        guard try account.switchProfile(profile) else { return }
        await home.profileLoad?.value
    }

    /// Answers who's watching. The profile that was used last is already signed in.
    func chooseProfile(_ profile: SavedProfile) async throws {
        if profile.id == account.session.map({ SavedProfile.identifier(for: $0) }) {
            account.finishChoosingProfile()
        } else {
            try await switchProfile(profile)
        }
    }

    func signOut() {
        account.signOut()
#if !os(tvOS)
        // Signing out can fail, and then everyone keeps what they have.
        if account.session == nil {
            downloads.removeAll(exceptFor: [])
        }
#endif
    }

    /// Says where a profile's library is now. Home may have been waiting for it.
    func setAddress(_ value: String, for profile: SavedProfile) async throws {
        try await account.setAddress(value, for: profile)
        Task { await connectionMayHaveChanged() }
    }

    func removeProfile(_ profile: SavedProfile) throws {
        try account.removeProfile(profile)
#if !os(tvOS)
        downloads.removeAll(exceptFor: account.savedProfiles.map(\.session.userID))
#endif
    }
}
