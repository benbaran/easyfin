import CinewispCore
import Foundation
import Observation
import StoreKit

/// Knows whether someone is trying the app, bought it, or still has to decide.
@MainActor
@Observable
final class PurchasesModel {
    private(set) var isWorking = false
    private(set) var errorMessage: String?
    private(set) var prices: [StoreItem: String] = [:]
    private var purchases: [StoreItem: Date] = [:]
    /// Reads what was bought before. Playing waits for this right after launch.
    private(set) var opening: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private let purchaseStore: any PurchaseStore
    /// Tests move the clock forward.
    var now: () -> Date = { .now }

    init(purchaseStore: any PurchaseStore) {
        self.purchaseStore = purchaseStore
    }

    var access: AppAccess {
        AppAccess(isBought: purchases[.fullApp] != nil, trialStart: purchases[.trial], now: now())
    }

    /// Whether the App Store has everything the offer talks about.
    var isOffered: Bool { prices.count == StoreItem.allCases.count }
    var price: String? { prices[.fullApp] }

    /// Whether someone has to decide before anything plays.
    var needsDecision: Bool {
        switch access {
        case .bought, .trial: false
        case .ended: true
        // Nobody should be kept from watching because the App Store can't be reached.
        case .notStarted: isOffered
        }
    }

    func start() {
        guard watcher == nil else { return }
        opening = Task {
            purchases = await purchaseStore.purchases()
            opening = nil
        }
        watcher = Task { [weak self, purchaseStore] in
            await self?.loadPrices()
            for await _ in purchaseStore.changes {
                await self?.refresh()
            }
        }
    }

    func loadPrices() async {
        guard !isOffered, let prices = try? await purchaseStore.prices() else { return }
        self.prices = prices
    }

    /// - Returns: Whether it worked.
    func buy(_ item: StoreItem) async -> Bool {
        await perform(orExplain: item == .trial ? .unfinishedTrial : .unfinishedPurchase) {
            try await self.purchaseStore.buy(item)
        }
    }

    func restore() async -> Bool {
        await perform(orExplain: .unfinishedRestore) {
            try await self.purchaseStore.restore()
            await self.refresh()
            guard self.access != .notStarted, self.access != .ended else { throw PurchaseError.nothingToRestore }
            return true
        }
    }

    func clearError() {
        errorMessage = nil
    }

    private func refresh() async {
        purchases = await purchaseStore.purchases()
    }

    private func perform(orExplain unfinished: PurchaseError, _ action: () async throws -> Bool) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let isDone = try await action()
            await refresh()
            if !isDone { errorMessage = unfinished.errorDescription }
            return isDone
        } catch let error as PurchaseError {
            errorMessage = error.errorDescription
        } catch Product.PurchaseError.purchaseNotAllowed {
            errorMessage = PurchaseError.blocked.errorDescription
        } catch StoreKitError.userCancelled {
            errorMessage = unfinished.errorDescription
        } catch {
            errorMessage = PurchaseError.unavailable.errorDescription
        }
        return false
    }
}
