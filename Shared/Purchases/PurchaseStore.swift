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
#elseif os(macOS)
        "open System Settings, choose Screen Time, and allow In-app Purchases for the App Store"
#else
        "open Settings, tap Screen Time, and allow In-app Purchases for the App Store"
#endif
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
