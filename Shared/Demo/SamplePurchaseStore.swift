import CinewispCore
import Foundation
import Observation
import StoreKit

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
