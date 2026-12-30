import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = MainTab.home
#if os(iOS)
    @State private var deviceToApprove: AppState.ScannedCode?
    @State private var invitationToAccept: Invitation?
#endif

    private enum MainTab {
        case home, browse, lists, search, profile
    }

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
#if os(iOS)
        // Outside the signed-in screens, because most people who are invited have never signed in.
        .popup(item: $invitationToAccept) { AcceptInvitationView(invitation: $0).environment(appState) }
        // Like a scanned code, an invitation often starts the app and waits for the screen.
        .task(id: invitationToShow) {
            guard let invitation = invitationToShow else { return }
            invitationToAccept = invitation
            appState.invitationToAccept = nil
        }
#endif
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

#if os(iOS)
    private var invitationToShow: Invitation? {
        scenePhase == .active ? appState.invitationToAccept : nil
    }

    private var scannedCodeToShow: String? {
        scenePhase == .active ? appState.deviceToApprove?.id : nil
    }
#endif

    private var profileID: String? {
        appState.account.session.map { SavedProfile.identifier(for: $0) }
    }

    private var appTabs: some View {
        TabView(selection: $selectedTab) {
                HomeView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(MainTab.home)

                BrowseView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("Browse", systemImage: "square.grid.2x2") }
                    .tag(MainTab.browse)

                MyListsView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("My Lists", systemImage: "list.star") }
                    .tag(MainTab.lists)

                SearchView()
                    .miniPlayer(for: appState)
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(MainTab.search)

#if os(tvOS)
                // iPhone and iPad open this from the top of each main screen, which leaves room for every tab in a narrow window.
                AccountView()
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                    .tag(MainTab.profile)
#endif
        }
        // Pages and search results belong to the person who opened them.
        .id(profileID)
        .onChange(of: profileID) {
            selectedTab = .home
        }
        .onChange(of: appState.titleToShow) { _, title in
            if title != nil {
                selectedTab = .home
            }
        }
        .systemMiniPlayer(for: appState)
        .keepsStatusBarClear()
        .itemActionPrompts(for: appState.actions)
#if os(iOS)
        .popup(item: $deviceToApprove) { ApproveDeviceView(code: $0.id).environment(appState) }
        // Scanning often starts the app, and some systems drop a question that comes before the screen is ready.
        .task(id: scannedCodeToShow) {
            guard let code = scannedCodeToShow else { return }
            deviceToApprove = AppState.ScannedCode(id: code)
            appState.deviceToApprove = nil
        }
#endif
        .fullScreenCover(isPresented: Binding(
            get: { appState.isPlayerPresented || appState.isOfferPresented },
            set: { if !$0 { appState.closeCover() } }
        )) {
            // On a Mac, what opens over all tabs doesn't get this by itself, and the app would crash.
            Group {
                if appState.isOfferPresented {
                    OfferView()
                } else if let playback = appState.playback {
                    PlayerView(controller: playback)
                }
            }
            .environment(appState)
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

extension EnvironmentValues {
    /// The pages that are open, for menus, where a link can't be used.
    @Entry var navigationPath: Binding<NavigationPath>?
}

/// Every page that isn't about one item. Pages open by value everywhere, because a link that holds its page
/// itself keeps the links on that page from opening anything.
enum CinewispPage: Hashable, View {
    case recentlyAdded(title: String, libraryID: String)
    case genre(String)
    case favorites
    case collections
    case artists
    case albums
    case songs
#if os(iOS)
    case downloads
#endif

    var body: some View {
        switch self {
        case .recentlyAdded(let title, let libraryID):
            ItemListView(title: title, parentID: libraryID, initialFilters: LibraryFilters(sort: .recent))
        case .genre(let genre):
            ItemListView(title: genre, initialFilters: LibraryFilters(genre: genre))
        case .favorites:
            ItemListView(title: "Favorites", initialFilters: LibraryFilters(favoritesOnly: true))
        case .collections:
            ItemListView(title: "Collections", initialFilters: LibraryFilters(collectionsOnly: true))
        case .artists:
            MusicListView(title: "Artists", category: .artists)
        case .albums:
            MusicListView(title: "Albums", category: .albums(artistID: nil))
        case .songs:
            MusicListView(title: "Songs", category: .songs(albumID: nil))
#if os(iOS)
        case .downloads:
            DownloadsView()
#endif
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
        .navigationDestination(for: CinewispPage.self) { $0 }
    }
}
