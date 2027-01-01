@testable import Cinewisp
import Foundation
import StoreKit

/// An App Store where the test decides what happens.
@MainActor
final class TestPurchaseStore: PurchaseStore {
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
