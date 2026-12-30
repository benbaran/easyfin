import CinewispCore
import Foundation
import Observation
import StoreKit

/// What the App Store sells for this app. Both are bought once and belong to someone's Apple Account.
enum StoreItem: String, CaseIterable, Sendable {
    /// Costs nothing. Apple asks for trials of apps without a subscription to work this way.
    case trial = "io.github.benbaran.easyfin.trial"
    case fullApp = "io.github.benbaran.easyfin.full"
}

/// The App Store, or a stand-in for it in Demo Mode and tests.
@MainActor
protocol PurchaseStore: AnyObject {
    /// What each item costs, written the way people in this country write it.
    func prices() async throws -> [StoreItem: String]
    /// When each item was first bought, on any device. Works without a connection.
    func purchases() async -> [StoreItem: Date]
    /// - Returns: `false` when someone changed their mind, or the App Store turned down their sign-in.
    func buy(_ item: StoreItem) async throws -> Bool
    func restore() async throws
    /// Purchases from elsewhere, such as another device or a parent's approval.
    var changes: AsyncStream<Void> { get }
}

enum PurchaseError: LocalizedError {
    case unavailable, blocked, needsApproval, nothingToRestore
    /// The App Store says "canceled" both when someone changes their mind and when it turns down their sign-in.
    case unfinishedTrial, unfinishedPurchase, unfinishedRestore

    var errorDescription: String? {
        switch self {
        case .unavailable: "The App Store isn't answering. Check your internet connection, then try again."
        case .blocked:
            "Purchases are turned off on this device, so the free trial can't start and the app can't be bought. "
                + "To turn them on, \(Self.settingsSteps). Then try again."
        case .needsApproval: "Your family organizer needs to approve this first. You can keep browsing until then."
        case .nothingToRestore: "There's no earlier purchase on this Apple Account."
        case .unfinishedTrial: "The free trial hasn't started. \(Self.laterAdvice)"
        case .unfinishedPurchase: "The app wasn't bought, and you weren't charged. \(Self.laterAdvice)"
        case .unfinishedRestore: "Your purchase wasn't restored. \(Self.laterAdvice)"
        }
    }

    private static let laterAdvice = "If you didn't cancel, the App Store may be having trouble. Wait a while, then try again."

    private static var settingsSteps: String {
#if os(tvOS)
        "open Settings, choose General, then Restrictions, and allow In-App Purchases"
#else
        "open Settings, tap Screen Time, and allow In-app Purchases for the App Store"
#endif
    }
}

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

final class ApplePurchaseStore: PurchaseStore {
    func prices() async throws -> [StoreItem: String] {
        let products = try await Product.products(for: StoreItem.allCases.map(\.rawValue))
        return Dictionary(uniqueKeysWithValues: products.compactMap { product in
            StoreItem(rawValue: product.id).map { ($0, product.displayPrice) }
        })
    }

    func purchases() async -> [StoreItem: Date] {
        var purchases: [StoreItem: Date] = [:]
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, let item = StoreItem(rawValue: transaction.productID) else { continue }
            // Someone can have an item twice: their own, and one that their family shares.
            purchases[item] = min(purchases[item] ?? .distantFuture, transaction.originalPurchaseDate)
        }
        return purchases
    }

    func buy(_ item: StoreItem) async throws -> Bool {
        // Parents, workplaces, and schools can turn purchases off.
        guard AppStore.canMakePayments else { throw PurchaseError.blocked }
        guard let product = try await Product.products(for: [item.rawValue]).first else { throw PurchaseError.unavailable }
        switch try await product.purchase() {
        case .success(.verified(let transaction)):
            await transaction.finish()
            return true
        case .success(.unverified): throw PurchaseError.unavailable
        case .pending: throw PurchaseError.needsApproval
        case .userCancelled: return false
        @unknown default: return false
        }
    }

    func restore() async throws {
        try await AppStore.sync()
    }

    var changes: AsyncStream<Void> {
        AsyncStream { continuation in
            let updates = Task {
                for await result in Transaction.updates {
                    if case .verified(let transaction) = result {
                        await transaction.finish()
                    }
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in updates.cancel() }
        }
    }
}

#if DEBUG
/// Sells nothing. Demo Mode shows the last days of a trial, and most tests never see an offer.
final class SamplePurchaseStore: PurchaseStore {
    private var bought: [StoreItem: Date]
    private let isBlocked: Bool
    private let isUnfinished: Bool

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        isBlocked = arguments.contains("-ui-testing-purchases-blocked")
        isUnfinished = arguments.contains("-ui-testing-purchases-unfinished")
        bought = if arguments.contains("-ui-testing-trial-new") {
            [:]
        } else if arguments.contains("-ui-testing-trial-ended") {
            [.trial: .now.addingTimeInterval(-40.0 * 86_400)]
        } else if arguments.contains("-demo-mode") || arguments.contains("-ui-testing-trial-ending") {
            [.trial: .now.addingTimeInterval(-27.5 * 86_400)]
        } else {
            [.fullApp: .now]
        }
    }

    func prices() async throws -> [StoreItem: String] { [.trial: "$0.00", .fullApp: "$1.99"] }
    func purchases() async -> [StoreItem: Date] { bought }

    func buy(_ item: StoreItem) async throws -> Bool {
        if isBlocked {
            // The App Store takes a moment to answer too.
            try await Task.sleep(for: .seconds(1))
            throw PurchaseError.blocked
        }
        guard !isUnfinished else { return false }
        bought[item] = .now
        return true
    }

    func restore() async throws {}
    let changes = AsyncStream<Void> { $0.finish() }
}
#endif
