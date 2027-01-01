import CinewispCore
import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = MainTab.home
#if os(iOS)
    @State private var deviceToApprove: OutsideRequests.ScannedCode?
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
            appState.outsideRequests.invitationToAccept = nil
        }
#endif
        .onOpenURL { url in
            Task { await appState.outsideRequests.open(url) }
        }
        .onChange(of: scenePhase) { previous, phase in
            guard phase == .active, previous != .active else { return }
            Task { await appState.connectionMayHaveChanged() }
        }
        .task { await appState.followConnection() }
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
        scenePhase == .active ? appState.outsideRequests.invitationToAccept : nil
    }

    private var scannedCodeToShow: String? {
        scenePhase == .active ? appState.outsideRequests.deviceToApprove?.id : nil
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
        .onChange(of: appState.outsideRequests.titleToShow) { _, title in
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
            deviceToApprove = OutsideRequests.ScannedCode(id: code)
            appState.outsideRequests.deviceToApprove = nil
        }
#endif
        .fullScreenCover(isPresented: Binding(
            get: { appState.nowPlaying.isPlayerPresented || appState.nowPlaying.isOfferPresented },
            set: { if !$0 { appState.nowPlaying.closeCover() } }
        )) {
            // On a Mac, what opens over all tabs doesn't get this by itself, and the app would crash.
            Group {
                if appState.nowPlaying.isOfferPresented {
                    OfferView()
                } else if let playback = appState.nowPlaying.playback {
                    PlayerView(controller: playback)
                        // A title opened during another one needs a new screen, because only that starts it.
                        .id(ObjectIdentifier(playback))
                }
            }
            .environment(appState)
        }
    }
}
