import CinewispCore
import Foundation
import Observation

/// What someone asks for from outside the app: a link, a code, an invitation, Siri, Spotlight, or the widget.
@MainActor
@Observable
final class OutsideRequests {
    private let account: AccountModel
    private let home: HomeModel
    private let nowPlaying: NowPlaying

    init(account: AccountModel, home: HomeModel, nowPlaying: NowPlaying) {
        self.account = account
        self.home = home
        self.nowPlaying = nowPlaying
    }

    /// Someone else is watching now, so the previous person's title doesn't open.
    func clear() {
        titleToShow = nil
    }

#if os(iOS)
    struct ScannedCode: Identifiable {
        let id: String
    }

    /// The code someone scanned on another device. A question asks before signing it in.
    var deviceToApprove: ScannedCode?
#endif
#if !os(tvOS)
    /// The invitation someone opened. A screen asks before joining.
    var invitationToAccept: Invitation?
#endif

    func open(_ url: URL) async {
#if os(iOS)
        if let code = DeviceApproval.code(from: url) {
            // The question needs the screen that a video would cover.
            nowPlaying.closePlayer()
            deviceToApprove = ScannedCode(id: code)
            return
        }
#endif
#if !os(tvOS)
        if Invitation.isInvitation(url) {
            nowPlaying.closePlayer()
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
                try account.switchProfile(profile)
                await home.profileLoad?.value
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
        guard account.client != nil else { return nil }
        return try await account.ask { try await $0.item(id: id) }
    }

    /// Movies and shows first, because their names are shorter and what people usually mean.
    func titles(named name: String) async throws -> [JellyfinItem] {
        var found: [JellyfinItem] = []
        for group in [SearchGroup.movies, .shows, .episodes, .videos] {
            guard account.client != nil else { break }
            found += try await account.ask {
                try await $0.itemPage(searchTerm: name, itemTypes: group.itemTypes, limit: 10).items
            }
        }
        return found
    }

    func playTitle(id: String) async {
        await useTitle(id: id) { nowPlaying.playFromCard($0) }
    }

    func showTitle(id: String) async {
        await useTitle(id: id) {
            nowPlaying.closePlayer()
            titleToShow = $0
        }
    }

    func continueWatching() async {
        account.finishChoosingProfile()
        if home.resumeItems.isEmpty, home.nextUpItems.isEmpty {
            await home.load()
        }
        if let item = home.resumeItems.first ?? home.nextUpItems.first {
            nowPlaying.play(item)
        }
    }

    private func useTitle(id: String, _ action: (JellyfinItem) -> Void) async {
        // Asking for a video already says who's watching.
        account.finishChoosingProfile()
        guard account.client != nil else { return }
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
}
