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
        return AppState()
    }

    /// Stands in for what a made-up library can't do. Always `nil` in released apps.
    let simulation: (any Simulation)?
    let choices: SavedChoices
    let watching: WatchingSettings
    let servers: ServerFinder
    let account: AccountModel
    let playlists: PlaylistsModel
    let home: HomeModel
    let pictures: PicturePreparer
    let actions: ItemActions
    let purchases: PurchasesModel
#if !os(tvOS)
    let downloads: DownloadsModel
#endif
#if os(iOS)
    let invitations: InvitationsModel
#endif
    /// What's playing now. Music continues here after its screen closes.
    private(set) var playback: PlaybackController?
    private(set) var isPlayerPresented = false
    private var homeLoad: Task<Void, Never>?
    /// Shown instead of a player: the free trial, or the purchase after it.
    private(set) var isOfferPresented = false
    /// What someone wanted to play when the offer came up.
    private var playAfterOffer: (() -> Void)?

    /// The parameters let tests supply their own storage and server.
    init(
        credentialStore: CredentialStore = CredentialStore(),
        defaults: UserDefaults = .standard,
        locator: ServerLocator = ServerLocator(),
        purchaseStore: any PurchaseStore = ApplePurchaseStore(),
        downloadFolder: URL? = nil,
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
            locator: locator,
            makeClient: makeClient
        )
        playlists = PlaylistsModel(account: account)
        pictures = PicturePreparer(account: account, filterStore: choices.filters)
        home = HomeModel(
            account: account, playlists: playlists, pictures: pictures, offersToSystemSearch: simulation == nil
        )
        actions = ItemActions(account: account, home: home)
#if !os(tvOS)
        downloads = DownloadsModel(
            account: account,
            choices: choices,
            store: downloadFolder.map(DownloadStore.init) ?? .standard,
            isSimulated: simulation != nil
        )
        actions.onChange = { [downloads] in downloads.apply($0) }
#endif
#if os(iOS)
        invitations = InvitationsModel(account: account, defaults: defaults)
#endif
        pictures.canWork = { [weak self] in self?.hasTimeForPictures ?? false }
        account.onChange = { [weak self] in
            guard let self else { return }
            stopPlayback()
            pictures.clear()
            home.clear()
            playlists.clear()
            actions.clear()
#if os(iOS)
            invitations.clear()
#endif
            // However someone new became the current profile, Home and the widget are theirs now.
            homeLoad = account.session == nil ? nil : Task { await self.home.load() }
        }
    }

    var client: JellyfinClient? { account.client }

    /// A video needs the whole connection, and someone saving their battery or data needs both.
    private var hasTimeForPictures: Bool {
        let process = ProcessInfo.processInfo
        let network = NetworkConditions.shared
        return playback?.isMusic != false && AppActivity.isInFront
            && !process.isLowPowerModeEnabled && [.nominal, .fair].contains(process.thermalState)
            && !network.isOffline && !network.isDataLimited
    }

    private var localVideos: (any LocalVideos)? {
#if !os(tvOS)
        downloads
#else
        nil
#endif
    }

    /// Returns text to show for a failed request, or `nil` when nothing should be shown.
    func presentableMessage(for error: Error) -> String? {
        account.presentableMessage(for: error)
    }

    /// The device joined another network, or the app came back. The server may answer somewhere else now.
    func connectionMayHaveChanged() async {
        await purchases.loadPrices()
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
        await homeLoad?.value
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

#if os(iOS)
    struct ScannedCode: Identifiable {
        let id: String
    }

    /// The code someone scanned on another device. A question asks before signing it in.
    var deviceToApprove: ScannedCode?
    /// The invitation someone opened. A screen asks before joining.
    var invitationToAccept: Invitation?
#endif

    func open(_ url: URL) async {
#if os(iOS)
        if let code = DeviceApproval.code(from: url) {
            // The question needs the screen that a video would cover.
            closePlayer()
            deviceToApprove = ScannedCode(id: code)
            return
        }
        if Invitation.isInvitation(url) {
            closePlayer()
            invitationToAccept = Invitation(opening: url)
            if invitationToAccept == nil {
                account.errorMessage = "That invitation didn't open completely. Open it again, or ask for a new one."
            }
            return
        }
#endif
        guard let deepLink = TopShelfDeepLink.parse(url) else {
            return
        }
        if let profile = account.savedProfiles.first(where: { $0.id == deepLink.profileID }),
           deepLink.profileID != account.session.map({ SavedProfile.identifier(for: $0) }) {
            do {
                try await switchProfile(profile)
            } catch {
                account.errorMessage = UserFacingError.message(for: error)
                return
            }
        }
        await playTitle(id: deepLink.itemID)
    }

    // MARK: Siri, Spotlight, and Top Shelf

    /// The title page to open, asked for outside the app. Home shows it and clears this.
    var titleToShow: JellyfinItem?

    func item(id: String) async throws -> JellyfinItem? {
        guard client != nil else { return nil }
        return try await account.ask { try await $0.item(id: id) }
    }

    /// Movies and shows first, because their names are shorter and what people usually mean.
    func titles(named name: String) async throws -> [JellyfinItem] {
        var found: [JellyfinItem] = []
        for group in [SearchGroup.movies, .shows, .episodes, .videos] {
            guard client != nil else { break }
            found += try await account.ask {
                try await $0.itemPage(searchTerm: name, itemTypes: group.itemTypes, limit: 10).items
            }
        }
        return found
    }

    func playTitle(id: String) async {
        await useTitle(id: id) { playFromCard($0) }
    }

    func showTitle(id: String) async {
        await useTitle(id: id) {
            closePlayer()
            titleToShow = $0
        }
    }

    func continueWatching() async {
        account.finishChoosingProfile()
        if home.resumeItems.isEmpty, home.nextUpItems.isEmpty {
            await home.load()
        }
        if let item = home.resumeItems.first ?? home.nextUpItems.first {
            play(item)
        }
    }

    private func useTitle(id: String, _ action: (JellyfinItem) -> Void) async {
        // Asking for a video already says who's watching.
        account.finishChoosingProfile()
        guard client != nil else { return }
        do {
            if let item = try await item(id: id) {
                action(item)
            }
            account.errorMessage = nil
        } catch is CancellationError {
            // Someone else is watching now.
        } catch {
            account.errorMessage = "That video isn't available right now. Open it from Home instead."
        }
    }

    /// - Parameters:
    ///   - queue: Everything to play, including the item. Empty plays only the item.
    ///   - fromBeginning: Ignores where someone stopped last time.
    ///   - isShuffled: Mixes up what follows the item.
    func play(
        _ item: JellyfinItem,
        queue: [JellyfinItem] = [],
        fromBeginning: Bool = false,
        isShuffled: Bool = false
    ) {
        guard let client else { return }
        if let opening = purchases.opening {
            Task {
                await opening.value
                play(item, queue: queue, fromBeginning: fromBeginning, isShuffled: isShuffled)
            }
            return
        }
        guard !purchases.needsDecision else {
            showOffer { [weak self] in
                self?.play(item, queue: queue, fromBeginning: fromBeginning, isShuffled: isShuffled)
            }
            return
        }
        playback?.stop()
        if let playback, !playback.isMusic {
            // It was still playing on a TV.
            showProgress(of: playback)
        }
        playback = PlaybackController(
            client: client,
            item: item,
            queue: queue,
            fromBeginning: fromBeginning,
            isShuffled: isShuffled,
            preferencesStore: choices.playback,
            copyStore: choices.copies,
            localVideos: localVideos,
            simulation: simulation,
            findClient: { [weak self] in
                await self?.account.locateServer(searchesNearby: true)
                return self?.client
            },
            presentableMessage: { [weak self] in self?.account.presentableMessage(for: $0) }
        )
#if os(macOS)
        // Music plays along the bottom of the window. Only a video gets a window of its own.
        isPlayerPresented = item.type != "Audio"
#else
        isPlayerPresented = true
#endif
    }

    // MARK: Free trial

    func showOffer(then action: (() -> Void)? = nil) {
        // The offer takes the player's place, so nothing may keep playing behind it.
        if action != nil { stopPlayback() }
        purchases.clearError()
        playAfterOffer = action
        isOfferPresented = true
    }

    func closeOffer() {
        isOfferPresented = false
        playAfterOffer = nil
    }

    /// Closes whatever covers the whole screen.
    func closeCover() {
        if isOfferPresented {
            closeOffer()
        } else {
            closePlayer()
        }
    }

    /// Someone started the trial or bought the app, so what they asked for can play.
    func continueAfterOffer() {
        guard isOfferPresented else { return }
        let action = playAfterOffer
        closeOffer()
        action?()
    }

    /// Starts a title without opening its page. A show starts with the episode someone would watch next.
    @discardableResult
    func playFromCard(_ item: JellyfinItem) -> Task<Void, Never>? {
        guard item.type == "Series" else {
            play(item)
            return nil
        }
        return actions.perform { [weak self] _ in
            guard let self else { return }
            if let episode = try await account.ask({
                try await $0.episodeToPlay(in: item, seasons: try await $0.seasons(for: item.id))
            }) {
                play(episode)
            }
        }
    }

    /// Music, or a video on a TV, that goes on while its full screen is closed.
    var minimizedPlayback: PlaybackController? {
        isPlayerPresented ? nil : playback
    }

    func showPlayer() {
        isPlayerPresented = playback != nil
    }

    func closePlayer() {
        isPlayerPresented = false
#if !os(tvOS)
        if let playback, playback.isMusic || playback.isOnTelevision, playback.errorMessage == nil { return }
#endif
        finishPlayback()
    }

    /// Ends playback for good, and shows what was watched everywhere.
    func finishPlayback() {
        let watched = playback
        stopPlayback()
        showProgress(of: watched)
    }

    private func showProgress(of watched: PlaybackController?) {
        Task {
            // Asking sooner would show where the previous visit stopped.
            await watched?.stopReport?.value
            await home.loadProgress()
            if let watched, !watched.isMusic {
                await actions.refresh(watched.item)
            }
        }
    }

    func stopPlayback() {
        playback?.stop()
        playback = nil
        isPlayerPresented = false
    }
}
