import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.isRestoringSession {
            ProgressView("Loading EasyFin...")
        } else if appState.session == nil {
            SignInView()
        } else {
            TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house.fill") }

                SearchView()
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }

                AccountView()
                    .tabItem { Label("Account", systemImage: "person.crop.circle") }
            }
            .tint(.purple)
            .onOpenURL { url in
                Task { await appState.open(url) }
            }
            .fullScreenCover(item: Binding(
                get: { appState.pendingPlaybackItem },
                set: { if $0 == nil { appState.clearPendingPlayback() } }
            )) { item in
                if let client = appState.client {
                    PlayerView(client: client, item: item)
                }
            }
        }
    }
}
