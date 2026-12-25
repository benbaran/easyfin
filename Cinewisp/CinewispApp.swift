import SwiftUI

@main
struct CinewispApp: App {
    @State private var appState = AppState()

    init() {
        // The first reading takes a moment, so start before anything plays.
        _ = NetworkConditions.shared
    }

    var body: some Scene {
        WindowGroup {
            if Self.isRunningUnitTests {
                // The tests create what they need, so nothing should look for servers behind them.
                EmptyView()
            } else {
                ContentView()
                    .environment(appState)
                    .tint(Style.accent)
            }
        }
    }

    private static var isRunningUnitTests: Bool {
#if DEBUG
        NSClassFromString("XCTestCase") != nil
#else
        false
#endif
    }
}
