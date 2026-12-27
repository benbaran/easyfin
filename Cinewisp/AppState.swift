import Foundation
import Observation
import UIKit

/// Connects the app's parts: who is signed in, what they can browse, and what's playing.
@MainActor
@Observable
final class AppState {
    /// Built-in sample content for Demo Mode and UI tests. Always `nil` in released apps.
    static let samples: (any SampleContent)? = {
#if DEBUG
        SampleLibrary.requestedAtLaunch()
#else
        nil
#endif
    }()
    static let itemPageSize = samples?.itemPageSize ?? ItemPages.defaultPageSize

    let servers: ServerFinder
    let account: AccountModel
    let playlists: PlaylistsModel
    let home: HomeModel
    let pictures: PicturePreparer
    let actions: ItemActions
#if os(iOS)
    let downloads: DownloadsModel
    let invitations: InvitationsModel
#endif
    /// What's playing now. Music continues here after its screen closes.
    private(set) var playback: PlaybackController?
    private(set) var isPlayerPresented = false
    private var homeLoad: Task<Void, Never>?

    /// The parameters let tests supply their own storage and server.
    init(
        credentialStore: CredentialStore = CredentialStore(),
        defaults: UserDefaults = .standard,
        locator: ServerLocator = ServerLocator(),
        makeClient: @escaping @MainActor (JellyfinSession) -> JellyfinClient = { JellyfinClient(session: $0) }
    ) {
        servers = ServerFinder(defaults: defaults, locator: locator)
        account = AccountModel(
            credentialStore: credentialStore,
            servers: servers,
            recentSearches: RecentSearchesStore(defaults: defaults),
            locator: locator,
            makeClient: makeClient
        )
        playlists = PlaylistsModel(account: account)
        pictures = PicturePreparer(account: account)
        home = HomeModel(account: account, playlists: playlists, pictures: pictures)
        actions = ItemActions(account: account, home: home)
#if os(iOS)
        downloads = DownloadsModel(account: account, defaults: defaults)
        invitations = InvitationsModel(account: account, defaults: defaults)
        actions.onChange = { [downloads] in downloads.apply($0) }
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
        return playback?.isMusic != false && UIApplication.shared.applicationState == .active
            && !process.isLowPowerModeEnabled && [.nominal, .fair].contains(process.thermalState)
            && !network.isOffline && !network.isDataLimited
    }

    private var localVideos: (any LocalVideos)? {
#if os(iOS)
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
        // Sample content never moves, and tests decide when to try again.
        guard Self.samples == nil else { return }
        account.restoreIfNeeded()
        guard account.session != nil else { return }
        let hasMoved = await account.locateServer()
        if hasMoved || home.librariesErrorMessage != nil {
            await home.load()
        } else if !home.isLoading {
            // Someone may have watched something on another device.
            await home.loadProgress()
        }
#if os(iOS)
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
#if os(iOS)
        // Signing out can fail, and then everyone keeps what they have.
        if account.session == nil {
            downloads.removeAll(exceptFor: [])
        }
#endif
    }

    func removeProfile(_ profile: SavedProfile) throws {
        try account.removeProfile(profile)
#if os(iOS)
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
        if let samples = Self.samples {
            return samples.item(id: id)
        }
        return try await client?.item(id: id)
    }

    /// Movies and shows first, because their names are shorter and what people usually mean.
    func titles(named name: String) async throws -> [JellyfinItem] {
        var found: [JellyfinItem] = []
        for group in [SearchGroup.movies, .shows, .episodes, .videos] {
            if let samples = Self.samples {
                found += samples.search(name, group: group, startIndex: 0, limit: 10).items
            } else if let client {
                found += try await client.itemPage(searchTerm: name, itemTypes: group.itemTypes, limit: 10).items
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
        playback?.stop()
        playback = PlaybackController(
            client: client,
            item: item,
            queue: queue,
            fromBeginning: fromBeginning,
            isShuffled: isShuffled,
            localVideos: localVideos,
            findClient: { [weak self] in
                await self?.account.locateServer(searchesNearby: true)
                return self?.client
            },
            presentableMessage: { [weak self] in self?.account.presentableMessage(for: $0) }
        )
        isPlayerPresented = true
    }

    /// Starts a title without opening its page. A show starts with the episode someone would watch next.
    func playFromCard(_ item: JellyfinItem) {
        guard item.type == "Series" else {
            play(item)
            return
        }
        actions.perform { [weak self] _ in
            guard let self, let client else { return }
            let episode = if let samples = Self.samples {
                samples.episodeToPlay(in: item)
            } else {
                try await client.episodeToPlay(in: item, seasons: try await client.seasons(for: item.id))
            }
            if let episode {
                play(episode)
            }
        }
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
        let watched = playback
        stopPlayback()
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
