@testable import Cinewisp
@testable import CinewispCore
import Foundation

extension AppState {
    /// The whole app with a pretend server. Nothing it saves outlives the test, and nothing it finds is real.
    /// - Parameters:
    ///   - defaults: Saved settings, for a test that opens the app again or prepares them.
    ///   - nearby: What a search of this network finds.
    static func forTest(
        store: CredentialStore = CredentialStore(dataStore: MemoryCredentials()),
        server: StubServer = StubServer { _ in .init(status: 503) },
        defaults: UserDefaults = MemoryDefaults(),
        nearby: [DiscoveredServer] = [],
        purchaseStore: (any PurchaseStore)? = nil,
        downloadFolder: URL? = nil,
        homeStore: HomeStore? = nil,
        savedAnswers: SavedAnswers? = nil
    ) -> AppState {
        AppState(
            credentialStore: store,
            defaults: defaults,
            locator: ServerLocator(urlSession: server.urlSession, nearby: { nearby }),
            purchaseStore: purchaseStore ?? TestPurchaseStore(),
            downloadFolder: downloadFolder ?? .temporaryDirectory.appending(path: UUID().uuidString),
            homeStore: homeStore,
            savedAnswers: savedAnswers
        ) { server.client(for: $0, savedAnswers: savedAnswers) }
    }
}
