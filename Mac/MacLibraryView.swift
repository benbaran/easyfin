import CinewispCore
import SwiftUI

/// The sidebar with everything in the library, and the page that's open beside it.
struct MacLibraryView: View {
    @Environment(AppState.self) private var appState
    @Bindable var navigation: MacNavigation
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            pages
            // Below everything, so it stays in place on every page.
            if let controller = appState.nowPlaying.minimizedPlayback {
                MacNowPlayingBar(controller: controller)
            }
        }
        .onChange(of: navigation.isSearching) { _, isSearching in
            guard isSearching else { return }
            isSearchFocused = true
            navigation.isSearching = false
        }
        .itemActionPrompts(for: appState.actions)
        .newPlaylistPrompt(isPresented: $navigation.isCreatingPlaylist, playlists: appState.playlists)
        .sheet(isPresented: $navigation.isInviting) {
            PageInSheet { InviteView(isAllowed: nil) } close: { navigation.isInviting = false }
        }
        .alert(
            "That didn't work",
            isPresented: Binding(
                get: { appState.account.errorMessage != nil },
                set: { if !$0 { appState.account.errorMessage = nil } }
            ),
            presenting: appState.account.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .movesWithPageKeys()
        .task { await appState.home.loadIfNeeded() }
    }

    private var pages: some View {
        NavigationSplitView {
            MacSidebar(navigation: navigation)
                .navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 300)
        } detail: {
            NavigationStack(path: $navigation.path) {
                Group {
                    if navigation.searchTerm.isEmpty {
                        page
                    } else {
                        MacSearchView(navigation: navigation)
                    }
                }
                .cinewispNavigationDestination()
            }
            .environment(\.navigationPath, $navigation.path)
            .environment(\.refreshCount, navigation.refreshCount)
        }
        .searchable(text: $navigation.query, placement: .toolbar, prompt: "Movies, shows, music")
        .searchFocused($isSearchFocused)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                MacProfileMenu()
            }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch navigation.selection ?? .home {
        case .home:
            MacHomeView()
        case .favorites:
            CinewispPage.favorites
        case .collections:
            CinewispPage.collections
        case .downloads:
            CinewispPage.downloads
        case .library(let id):
            if let library = appState.home.libraries.first(where: { $0.id == id }) {
                CinewispItemDestination(item: library)
                    .id(id)
            }
        case .playlist(let id):
            if let playlist = appState.playlists.all.first(where: { $0.id == id }) {
                CinewispItemDestination(item: playlist)
                    .id(id)
            } else {
                MessageView("Choose something from the list", systemImage: Style.playlistSymbol)
            }
        }
    }
}

private struct MacSidebar: View {
    @Environment(AppState.self) private var appState
    @Bindable var navigation: MacNavigation

    var body: some View {
        List(selection: $navigation.selection) {
            Section {
                row("Home", systemImage: "house", place: .home)
                row("Favorites", systemImage: "heart", place: .favorites)
                row("Collections", systemImage: "rectangle.stack", place: .collections)
                row("Downloads", systemImage: "arrow.down.circle", place: .downloads)
            }
            if !libraries.isEmpty {
                Section("Library") {
                    ForEach(libraries) { library in
                        row(library.name, systemImage: library.placeholderSymbol, place: .library(library.id))
                    }
                }
            }
            Section("Playlists") {
                ForEach(appState.playlists.all) { playlist in
                    row(playlist.name, systemImage: Style.playlistSymbol, place: .playlist(playlist.id))
                }
                Button {
                    navigation.isCreatingPlaylist = true
                } label: {
                    Label("New Playlist", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("new-playlist-button")
            }
        }
        .listStyle(.sidebar)
        .listItemTint(.monochrome)
    }

    /// Collections have a place of their own above.
    private var libraries: [JellyfinItem] { appState.home.libraries.filter { !$0.isCollectionsLibrary } }

    private func row(_ title: String, systemImage: String, place: MacNavigation.Place) -> some View {
        Label(title, systemImage: systemImage)
            .tag(place)
            .accessibilityIdentifier("sidebar-\(title)")
    }
}

/// Who's watching, and a quick way to switch.
private struct MacProfileMenu: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Menu {
            ForEach(appState.account.savedProfiles) { profile in
                let isCurrent = profile.id == current?.id
                Toggle(isOn: Binding(get: { isCurrent }, set: { _ in choose(profile) })) {
                    Text(profile.session.username)
                    Text(profile.serverName)
                }
            }
            Divider()
            SettingsLink { Text("Settings…") }
        } label: {
            Label(current?.session.username ?? "Profile", systemImage: "person.crop.circle")
        }
        .help("Profiles and settings")
        .accessibilityLabel(current.map { "Profile, \($0.session.username)" } ?? "Profile")
        .accessibilityIdentifier("profileButton")
    }

    private var current: SavedProfile? {
        let id = appState.account.session.map { SavedProfile.identifier(for: $0) }
        return appState.account.savedProfiles.first { $0.id == id }
    }

    private func choose(_ profile: SavedProfile) {
        guard profile.id != current?.id else { return }
        Task {
            do {
                try await appState.switchProfile(profile)
            } catch {
                appState.account.errorMessage = UserFacingError.message(for: error)
            }
        }
    }
}
