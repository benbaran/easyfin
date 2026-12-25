import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.isRestoringSession {
            ProgressView("Loading \(ClientIdentity.applicationName)...")
        } else if appState.session == nil {
            SignInView()
        } else {
            authenticatedView
        }
    }

    @ViewBuilder
    private var authenticatedView: some View {
#if os(iOS)
        if #available(iOS 18.0, *) {
            appTabs
                .tabViewStyle(.sidebarAdaptable)
        } else {
            appTabs
        }
#else
        appTabs
#endif
    }

    private var appTabs: some View {
        TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house.fill") }

                BrowseView()
                    .tabItem { Label("Browse", systemImage: "square.grid.2x2") }

                MyListsView()
                    .tabItem { Label("My Lists", systemImage: "list.star") }

                SearchView()
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }

                AccountView()
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
        .onOpenURL { url in
            Task { await appState.open(url) }
        }
        .fullScreenCover(item: Binding(
            get: { appState.pendingPlayback },
            set: { if $0 == nil { appState.clearPendingPlayback() } }
        )) { request in
            if let client = appState.client {
                PlayerView(
                    client: client,
                    item: request.item,
                    playlistItems: request.queue
                )
            }
        }
    }
}

struct CinewispItemDestination: View {
    let item: JellyfinItem

    var body: some View {
        if item.isPlaylist {
            PlaylistView(playlist: item)
        } else if item.isPlayable {
            ItemDetailView(item: item)
        } else if item.type == "MusicArtist" {
            MusicListView(title: item.name, category: .albums(artistID: item.id))
        } else if item.type == "MusicAlbum" {
            MusicListView(title: item.name, category: .songs(albumID: item.id))
        } else {
            ItemListView(title: item.name, parentID: item.id)
        }
    }
}

extension View {
    func cinewispNavigationDestination() -> some View {
        navigationDestination(for: JellyfinItem.self) { item in
            CinewispItemDestination(item: item)
        }
    }
}
