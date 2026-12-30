import CinewispCore
import SwiftUI

/// The app's own window for settings, opened with Command-comma like in every other app.
struct MacSettingsView: View {
    var body: some View {
        TabView {
            Tab("Watching", systemImage: "play.rectangle") { MacWatchingSettings() }
            Tab("Profiles", systemImage: "person.2") { MacProfileSettings() }
            Tab(ClientIdentity.applicationName, systemImage: "cart") { MacPurchaseSettings() }
        }
        .frame(width: Style.popupWidth * 1.2)
    }
}

private struct MacWatchingSettings: View {
    @Environment(AppState.self) private var appState
    @State private var preferences = PlaybackPreferencesStore().load()
    private let store = PlaybackPreferencesStore()

    var body: some View {
        Form {
            Section {
                Toggle("Play next episode automatically", isOn: $preferences.autoplaysNextEpisode)
                    .onChange(of: preferences.autoplaysNextEpisode) { _, isOn in store.update { $0.autoplaysNextEpisode = isOn } }
                Picker("Video quality", selection: $preferences.videoQuality) {
                    ForEach(VideoQuality.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: preferences.videoQuality) { _, quality in store.update { $0.videoQuality = quality } }
            } footer: {
                Text(preferences.videoQuality.explanation)
                    .foregroundStyle(Style.detail)
            }
            Section {
                Toggle("Download on a personal hotspot", isOn: Binding(
                    get: { appState.downloads.usesCellular },
                    set: { isOn in Task { await appState.downloads.setUsesCellular(isOn) } }
                ))
            } footer: {
                Text("Videos are large and can use a lot of data.")
                    .foregroundStyle(Style.detail)
            }
        }
        .settingsPage()
        .onAppear { preferences = store.load() }
    }
}

private struct MacProfileSettings: View {
    @Environment(AppState.self) private var appState
    @State private var openedProfile: SavedProfile?
    @State private var isShowingAwayAddress = false
    @State private var isAddingProfile = false
    @State private var isConfirmingSignOut = false

    var body: some View {
        Form {
            Section {
                ForEach(appState.account.savedProfiles) { profile in
                    Button {
                        openedProfile = profile
                    } label: {
                        HStack(spacing: Style.rowSpacing) {
                            ProfilePicture(profile: profile)
                                .frame(width: Style.thumbnailSize, height: Style.thumbnailSize)
                            VStack(alignment: .leading) {
                                Text(profile.session.username)
                                Text(profile.serverName)
                                    .font(.subheadline)
                                    .foregroundStyle(Style.detail)
                            }
                        }
                    }
                    .buttonStyle(RowButtonStyle())
                }
                Button("Add Another Profile…") { isAddingProfile = true }
            }
            if appState.account.session != nil {
                Section {
                    Button("Watch away from home…") { isShowingAwayAddress = true }
                }
                Section {
                    Button("Sign Out of All Profiles…", role: .destructive) { isConfirmingSignOut = true }
                }
            }
        }
        .settingsPage()
        // In sheets, because a page opened inside this window would confuse its row of panes.
        .sheet(item: $openedProfile) { profile in
            page { ProfileView(profileID: profile.id) } close: { openedProfile = nil }
        }
        .sheet(isPresented: $isShowingAwayAddress) {
            page { AwayAddressView() } close: { isShowingAwayAddress = false }
        }
        .sheet(isPresented: $isAddingProfile) {
            SignInView { isAddingProfile = false }
                .environment(appState)
                .popupSize()
        }
        .onChange(of: appState.account.revision) { isAddingProfile = false }
        .alert("Sign out of all profiles?", isPresented: $isConfirmingSignOut) {
            Button("Cancel", role: .cancel) {}
            Button("Sign Out", role: .destructive) { appState.signOut() }
        } message: {
            Text("Everyone will need to sign in again on this Mac, and all downloads are removed from it.")
        }
    }

    private func page(@ViewBuilder content: () -> some View, close: @escaping () -> Void) -> some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
                }
        }
        .environment(appState)
        .popupSize()
    }
}

private struct MacPurchaseSettings: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Form {
            if appState.purchases.access == .bought {
                LabeledContent(ClientIdentity.applicationName, value: "Yours. Thank you")
            } else {
                PurchaseSection()
            }
        }
        .settingsPage()
        .task { await appState.purchases.loadPrices() }
    }
}

extension View {
    /// The window is as tall as what's in it, like in Apple's apps.
    fileprivate func settingsPage() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}
