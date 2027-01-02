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
        .onChange(of: appState.outsideRequests.titleToShow, initial: true) { _, title in
            guard let title else { return }
            navigation.show(title)
            appState.outsideRequests.titleToShow = nil
        }
        // Another title takes the video's place and comes to the front.
        .onChange(of: appState.nowPlaying.playback.map(ObjectIdentifier.init)) { showOrClosePlayer() }
        .onChange(of: appState.nowPlaying.isPlayerPresented) { showOrClosePlayer() }
        .sheet(isPresented: Binding(get: { appState.nowPlaying.isOfferPresented }, set: { if !$0 { appState.nowPlaying.closeOffer() } })) {
            OfferView()
                .environment(appState)
                .popupSize()
        }
        .popup(item: Bindable(appState.outsideRequests).invitationToAccept) {
            AcceptInvitationView(invitation: $0).environment(appState)
        }
        .onOpenURL { url in Task { await appState.outsideRequests.open(url) } }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await appState.connectionMayHaveChanged()
        }
        .task { await appState.followConnection() }
    }

    private var profileID: String? {
        appState.account.session.map { SavedProfile.identifier(for: $0) }
    }

    private func showOrClosePlayer() {
        if appState.nowPlaying.isPlayerPresented {
            openWindow(id: CinewispMacApp.playerWindow)
        } else {
            dismissWindow(id: CinewispMacApp.playerWindow)
        }
    }
}
