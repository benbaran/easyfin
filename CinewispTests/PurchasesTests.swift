@testable import Cinewisp
@testable import CinewispCore
import Foundation
import StoreKit
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PurchasesTests {
    private let store = CredentialStore(dataStore: MemoryCredentials())
    private let purchaseStore = TestPurchaseStore()

    @Test
    func theFirstVideoWaitsUntilTheTrialStarts() async throws {
        let appState = try await makeAppState()
        appState.nowPlaying.play(Self.film)
        #expect(appState.nowPlaying.isOfferPresented)
        #expect(appState.nowPlaying.playback == nil)

        // Changing one's mind in Apple's question leaves the offer open. A turned down sign-in looks the same to the app.
        purchaseStore.accepts = false
        #expect(await !appState.purchases.buy(.trial))
        #expect(appState.purchases.errorMessage == PurchaseError.unfinishedTrial.errorDescription)
        #expect(appState.nowPlaying.isOfferPresented)

        purchaseStore.accepts = true
        #expect(await appState.purchases.buy(.trial))
        #expect(appState.purchases.errorMessage == nil)
        appState.nowPlaying.continueAfterOffer()
        #expect(!appState.nowPlaying.isOfferPresented)
        #expect(appState.nowPlaying.playback?.item.id == "film")
        #expect(appState.purchases.access == .trial(daysLeft: 30))
        appState.nowPlaying.stopPlayback()
    }

    @Test
    func afterTheTrialOnlyThePurchasePlays() async throws {
        purchaseStore.bought = [.trial: Self.daysFromNow(-31)]
        let appState = try await makeAppState()
        appState.nowPlaying.play(Self.film)
        #expect(appState.nowPlaying.isOfferPresented)
        appState.nowPlaying.closeOffer()
        #expect(appState.nowPlaying.playback == nil)

        appState.nowPlaying.play(Self.film)
        #expect(await appState.purchases.buy(.fullApp))
        appState.nowPlaying.continueAfterOffer()
        #expect(appState.nowPlaying.playback?.item.id == "film")
        appState.nowPlaying.stopPlayback()
    }

    @Test
    func tappingBuyTwiceAsksAppleOnce() async throws {
        let appState = try await makeAppState()
        purchaseStore.waits = true
        let first = Task { await appState.purchases.buy(.fullApp) }
        #expect(await eventually { purchaseStore.askedToBuy == 1 })
        #expect(await !appState.purchases.buy(.fullApp))
        #expect(purchaseStore.askedToBuy == 1)
        purchaseStore.waits = false
        #expect(await first.value)
        #expect(!appState.purchases.isWorking)
    }

    @Test
    func aVideoThatIsPlayingGoesOnWhenTheTrialEnds() async throws {
        purchaseStore.bought = [.trial: Self.daysFromNow(-29)]
        let appState = try await makeAppState()
        appState.nowPlaying.play(Self.film)
        #expect(appState.nowPlaying.playback != nil)
        appState.purchases.now = { Self.daysFromNow(2) }
        #expect(appState.purchases.access == .ended)
        #expect(appState.nowPlaying.playback != nil)
        #expect(!appState.nowPlaying.isOfferPresented)
        appState.nowPlaying.stopPlayback()
    }

    @Test
    func nobodyIsKeptFromWatchingWhenTheAppStoreIsMissing() async throws {
        purchaseStore.isReachable = false
        let appState = try await makeAppState()
        appState.nowPlaying.play(Self.film)
        #expect(appState.nowPlaying.playback != nil)
        appState.nowPlaying.stopPlayback()

        #expect(await !appState.purchases.buy(.fullApp))
        #expect(appState.purchases.errorMessage == PurchaseError.unavailable.errorDescription)
    }

    @Test(arguments: [PurchaseError.blocked as any Error, Product.PurchaseError.purchaseNotAllowed])
    func blockedPurchasesAreExplained(refusal: any Error) async throws {
        purchaseStore.refusal = refusal
        let appState = try await makeAppState()
        #expect(await !appState.purchases.buy(.trial))
        #expect(appState.purchases.errorMessage == PurchaseError.blocked.errorDescription)

        purchaseStore.refusal = nil
        #expect(await appState.purchases.buy(.trial))
        #expect(appState.purchases.errorMessage == nil)
    }

    @Test
    func anUnfinishedPurchaseOrRestoreIsExplained() async throws {
        purchaseStore.bought = [.trial: Self.daysFromNow(-31)]
        purchaseStore.accepts = false
        let appState = try await makeAppState()
        #expect(await !appState.purchases.buy(.fullApp))
        #expect(appState.purchases.errorMessage == PurchaseError.unfinishedPurchase.errorDescription)
        #expect(await !appState.purchases.restore())
        #expect(appState.purchases.errorMessage == PurchaseError.unfinishedRestore.errorDescription)
        #expect(appState.purchases.access == .ended)
    }

    @Test
    func playingRightAfterLaunchWaitsForEarlierPurchases() async throws {
        purchaseStore.bought = [.trial: .distantPast]
        try store.save(StubServer.session(user: "ana"))
        let appState = AppState.forTest(store: store, purchaseStore: purchaseStore)
        appState.purchases.start()
        appState.nowPlaying.play(Self.film)
        #expect(await eventually { appState.nowPlaying.isOfferPresented })
        #expect(appState.nowPlaying.playback == nil)
    }

    @Test
    func purchasesFromElsewhereCount() async throws {
        let appState = try await makeAppState()
        #expect(await !appState.purchases.restore())
        #expect(appState.purchases.errorMessage == PurchaseError.nothingToRestore.errorDescription)

        purchaseStore.bought = [.fullApp: .now]
        purchaseStore.announceChange()
        #expect(await eventually { appState.purchases.access == .bought })
        #expect(await appState.purchases.restore())
    }

    private static let film = JellyfinItem(
        id: "film", name: "Film", type: "Movie", overview: nil, productionYear: nil, seriesID: nil,
        runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
    )

    private static func daysFromNow(_ days: Double) -> Date {
        Date.now.addingTimeInterval(days * 86_400)
    }

    private func makeAppState() async throws -> AppState {
        try store.save(StubServer.session(user: "ana"))
        let appState = AppState.forTest(store: store, purchaseStore: purchaseStore)
        appState.purchases.start()
        await appState.purchases.opening?.value
        await appState.purchases.loadPrices()
        return appState
    }
}

private extension AppState {
    static func forTest(store: CredentialStore, purchaseStore: any PurchaseStore) -> AppState {
        let server = StubServer { _ in .init(json: StubServer.items([])) }
        return AppState(
            credentialStore: store,
            defaults: UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)") ?? .standard,
            purchaseStore: purchaseStore,
            makeClient: { server.client(for: $0) }
        )
    }
}

@MainActor
private final class TestPurchaseStore: PurchaseStore {
    var bought: [StoreItem: Date] = [:]
    var accepts = true
    var isReachable = true
    var refusal: (any Error)?
    /// Whether Apple's question stays open, for a few seconds at most.
    var waits = false
    private(set) var askedToBuy = 0
    private let announcements = AsyncStream<Void>.makeStream()

    var changes: AsyncStream<Void> { announcements.stream }

    func announceChange() { announcements.continuation.yield() }

    func prices() async throws -> [StoreItem: String] {
        isReachable ? [.trial: "€0.00", .fullApp: "€1.99"] : [:]
    }

    func purchases() async -> [StoreItem: Date] { bought }

    func buy(_ item: StoreItem) async throws -> Bool {
        guard isReachable else { throw PurchaseError.unavailable }
        askedToBuy += 1
        for _ in 0..<500 where waits { try await Task.sleep(for: .milliseconds(10)) }
        if let refusal { throw refusal }
        if accepts { bought[item] = .now }
        return accepts
    }

    func restore() async throws {
        if !accepts { throw StoreKitError.userCancelled }
    }
}
