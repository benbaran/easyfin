@testable import Cinewisp
import Foundation
import StoreKitTest
import Testing

/// Apple's own store, with Xcode's pretend App Store. It can't test buying: now and then a purchase never ends, or
/// shows up much later. `PurchasesTests` covers what the app does with every answer.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct ApplePurchaseStoreTests {
    private let store = ApplePurchaseStore()
    private let session: SKTestSession

    init() throws {
        // The items come from here rather than from a file, so they can't differ from what the app asks for.
        let shelf = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).storekit")
        try JSONSerialization.data(withJSONObject: Self.shelf).write(to: shelf)
        defer { try? FileManager.default.removeItem(at: shelf) }
        session = try SKTestSession(contentsOf: shelf)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    @Test
    func showsWhatEverythingCosts() async throws {
        #expect(try await store.prices() == [.trial: "$0.00", .fullApp: "$1.99"])
    }

    private static var shelf: [String: Any] {
        func product(_ item: StoreItem, _ name: String, price: String, isShared: Bool) -> [String: Any] {
            [
                "productID": item.rawValue, "referenceName": name, "internalID": name, "type": "NonConsumable",
                "displayPrice": price, "familyShareable": isShared,
                "localizations": [["locale": "en_US", "displayName": name, "description": name]]
            ]
        }
        return [
            "identifier": "Cinewisp",
            "version": ["major": 3, "minor": 0],
            "settings": ["_storefront": "USA"],
            "nonRenewingSubscriptions": [], "subscriptionGroups": [],
            "products": [
                product(.trial, "Trial", price: "0.00", isShared: false),
                product(.fullApp, "Full", price: "1.99", isShared: true)
            ]
        ]
    }
}
