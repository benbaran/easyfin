import CinewispCore
import Foundation
import Observation

/// What's playing in the whole app, whether its screen is open, and the offer that can take its place.
@MainActor
@Observable
final class NowPlaying {
    /// Music continues here after its screen closes.
    private(set) var playback: PlaybackController?
    private(set) var isPlayerPresented = false
    /// Shown instead of a player: the free trial, or the purchase after it.
    private(set) var isOfferPresented = false
    /// What someone wanted to play when the offer came up.
    private var playAfterOffer: (() -> Void)?

    private let account: AccountModel
    private let home: HomeModel
    private let actions: ItemActions
    private let purchases: PurchasesModel
    private let choices: SavedChoices
    private let localVideos: (any LocalVideos)?
    private let simulation: (any Simulation)?

    init(
        account: AccountModel,
        home: HomeModel,
        actions: ItemActions,
        purchases: PurchasesModel,
        choices: SavedChoices,
        localVideos: (any LocalVideos)?,
        simulation: (any Simulation)?
    ) {
        self.account = account
        self.home = home
        self.actions = actions
        self.purchases = purchases
        self.choices = choices
        self.localVideos = localVideos
        self.simulation = simulation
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
        guard let client = account.client else { return }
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
                return self?.account.client
            },
            handleFailure: { [weak self] in self?.account.handleFailure($0) }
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

    /// Songs that go well with a song, an album, or an artist. A song comes first itself.
    @discardableResult
    func playSimilarSongs(to item: JellyfinItem) -> Task<Void, Never> {
        actions.perform { [weak self] actions in
            guard let self else { return }
            let songs = try await account.ask { try await $0.similarSongs(to: item) }
            guard let first = songs.first, songs.count > 1 else {
                actions.errorMessage = "Your library has no similar songs yet."
                return
            }
            play(first, queue: songs)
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
            await watched?.reports.stopped?.value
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

#if os(macOS)
    /// Ends playback, and waits a moment for the library to hear about it.
    func stopBeforeQuitting(patience: Duration = .seconds(2)) async {
        let watched = playback
        stopPlayback()
        let (wait, waiting) = AsyncStream<Void>.makeStream()
        Task {
            await watched?.reports.stopped?.value
            waiting.finish()
        }
        Task {
            try? await Task.sleep(for: patience)
            waiting.finish()
        }
        for await _ in wait {}
    }
#endif
}
