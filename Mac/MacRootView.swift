import CinewispCore
import SwiftUI

/// Everything in the main window: signing in, choosing a profile, or the library.
struct MacRootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Bindable var navigation: MacNavigation

    var body: some View {
        Group {
            if appState.account.session == nil {
                SignInView()
            } else if appState.account.isChoosingProfile {
                ProfileChooserView()
            } else {
                MacLibraryView(navigation: navigation)
                    // Pages and search results belong to the person who opened them.
                    .id(profileID)
            }
        }
        .onChange(of: profileID) { navigation.go(to: .home) }
        .onChange(of: appState.titleToShow, initial: true) { _, title in
            guard let title else { return }
            navigation.show(title)
            appState.titleToShow = nil
        }
        // Another title takes the video's place and comes to the front.
        .onChange(of: appState.playback.map(ObjectIdentifier.init)) { showOrClosePlayer() }
        .onChange(of: appState.isPlayerPresented) { showOrClosePlayer() }
        .sheet(isPresented: Binding(get: { appState.isOfferPresented }, set: { if !$0 { appState.closeOffer() } })) {
            OfferView()
                .environment(appState)
                .popupSize()
        }
        .onOpenURL { url in Task { await appState.open(url) } }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await appState.connectionMayHaveChanged()
        }
    }

    private var profileID: String? {
        appState.account.session.map { SavedProfile.identifier(for: $0) }
    }

    private func showOrClosePlayer() {
        if appState.isPlayerPresented {
            openWindow(id: CinewispMacApp.playerWindow)
        } else {
            dismissWindow(id: CinewispMacApp.playerWindow)
        }
    }
}
