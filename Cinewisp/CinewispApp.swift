import SwiftUI

@main
struct CinewispApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .tint(.purple)
        }
    }
}
