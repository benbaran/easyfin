import AppIntents
import SwiftUI

@main
struct CinewispApp: App {
    @State private var appState: AppState

    init() {
        let appState = AppState.launch()
        _appState = State(initialValue: appState)
        AppDependencyManager.shared.add(dependency: appState)
        if !Self.isRunningUnitTests {
            // A widget or Siri can ask to play something before the first screen is ready.
            appState.purchases.start()
        }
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
#if os(iOS)
                    // Apple TV needs its own colors: with this, highlighted buttons in popups are white on white.
                    .tint(Style.accent)
#endif
            }
        }
#if os(iOS)
        .backgroundTask(.urlSession(matching: SystemTransfers.isSession)) { session in
            await appState.downloads.finishBackgroundEvents(of: session)
        }
#endif
    }

    private static var isRunningUnitTests: Bool {
#if DEBUG
        NSClassFromString("XCTestCase") != nil
#else
        false
#endif
    }
}
