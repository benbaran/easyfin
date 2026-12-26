import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if appState.account.session == nil {
                SignInView()
            } else if appState.account.isChoosingProfile {
                ProfileChooserView()
            } else {
                authenticatedView
            }
        }
        .onOpenURL { url in
            Task { await appState.open(url) }
        }
        .onChange(of: scenePhase) { previous, phase in
            guard phase == .active, previous != .active else { return }
            Task { await appState.connectionMayHaveChanged() }
        }
        .task {
            for await _ in NetworkConditions.shared.changes {
                await appState.connectionMayHaveChanged()
            }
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
                    .miniPlayer(for: appState)
                    .tabItem { Label("Home", systemImage: "house.fill") }

                BrowseView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("Browse", systemImage: "square.grid.2x2") }

                MyListsView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("My Lists", systemImage: "list.star") }

                SearchView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }

#if os(tvOS)
                // iPhone and iPad open this from the top of each main screen, which leaves room for every tab in a narrow window.
                AccountView()
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }
#endif
        }
        .systemMiniPlayer(for: appState)
        .itemActionPrompts(for: appState.actions)
        .fullScreenCover(isPresented: Binding(
            get: { appState.isPlayerPresented },
            set: { if !$0 { appState.closePlayer() } }
        )) {
            if let playback = appState.playback {
                PlayerView(controller: playback)
            }
        }
    }
}

struct CinewispItemDestination: View {
    let item: JellyfinItem

    var body: some View {
        if item.isPlaylist {
            PlaylistView(playlist: item)
        } else if item.hasDetails {
            ItemDetailView(item: item)
        } else if item.collectionType == "music" {
            MusicHomeView()
        } else if item.type == "MusicArtist" {
            MusicListView(title: item.name, category: .albums(artistID: item.id))
        } else if item.type == "MusicAlbum" {
            MusicListView(title: item.name, category: .songs(albumID: item.id))
        } else {
            ItemListView(title: item.name, parentID: item.id, isSeason: item.type == "Season")
        }
    }
}

extension View {
    func cinewispNavigationDestination() -> some View {
        navigationDestination(for: JellyfinItem.self) { item in
            CinewispItemDestination(item: item)
        }
        .navigationDestination(for: JellyfinPerson.self) { person in
            PersonView(person: person)
        }
    }
}
