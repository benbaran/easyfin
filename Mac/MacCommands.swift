import CinewispCore
import SwiftUI

/// Every command, so nothing is only a button somewhere.
struct MacCommands: Commands {
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    let appState: AppState
    let navigation: MacNavigation
    let player: MacPlayerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            TitleCommands(appState: appState)
            Divider()
            Button("New Playlist…") { inMainWindow { navigation.isCreatingPlaylist = true } }
                .keyboardShortcut("n")
                .disabled(!isBrowsing)
            Divider()
            Button("Invite Someone…") { inMainWindow { navigation.isInviting = true } }
                .disabled(!isBrowsing)
        }
        CommandGroup(after: .textEditing) {
            Button("Find…") { inMainWindow { navigation.isSearching = true } }
                .keyboardShortcut("f")
                .disabled(!isBrowsing)
        }
        SidebarCommands()
        CommandGroup(before: .sidebar) {
            place("Home", .home, "1")
            place("Favorites", .favorites, "2")
            place("Collections", .collections, "3")
            place("Downloads", .downloads, "4")
            Divider()
            BackCommand(navigation: navigation)
            Button("Refresh") {
                navigation.refresh()
                // For the rows on Home and the libraries in the sidebar.
                Task { await appState.home.load() }
            }
            .keyboardShortcut("r")
            .disabled(!isBrowsing)
            Divider()
        }
        CommandMenu("Playback") { PlaybackCommands(appState: appState, player: player) }
        CommandGroup(before: .windowList) {
            Button(ClientIdentity.applicationName) { openWindow(id: CinewispMacApp.mainWindow) }
                .keyboardShortcut("0")
        }
        CommandGroup(replacing: .help) {
            ForEach(HelpResource.allCases, id: \.self) { resource in
                Button(resource.title) {
                    if let url = URL(string: resource.address) { openURL(url) }
                }
            }
        }
    }

    private var isBrowsing: Bool { appState.account.session != nil && !appState.account.isChoosingProfile }

    private func inMainWindow(_ action: () -> Void) {
        openWindow(id: CinewispMacApp.mainWindow)
        action()
    }

    private func place(_ name: String, _ place: MacNavigation.Place, _ key: KeyEquivalent) -> some View {
        Button(name) { inMainWindow { navigation.go(to: place) } }
            .keyboardShortcut(key)
            .disabled(!isBrowsing)
    }
}

// These are views of their own, because a menu only follows what happens in the app from inside a view.

private struct BackCommand: View {
    let navigation: MacNavigation

    var body: some View {
        Button("Back") { navigation.goBack() }
            .keyboardShortcut("[")
            .disabled(navigation.path.isEmpty)
    }
}

/// For the title whose page is open.
private struct TitleCommands: View {
    @FocusedValue(\.title) private var title
    let appState: AppState

    var body: some View {
        let isPlayed = title?.userData?.played == true
        let isFavorite = title?.userData?.isFavorite == true
        Button("Play Title") {
            if let title { appState.nowPlaying.playFromCard(title) }
        }
        .keyboardShortcut(.return)
        .disabled(title.map { !$0.isPlayable && $0.type != "Series" } ?? true)
        Button(isPlayed ? "Mark Unwatched" : "Mark Watched") {
            if let title { appState.actions.perform { try await $0.setPlayed(!isPlayed, for: title) } }
        }
        .disabled(title?.canBeWatched != true)
        Button(isFavorite ? "Remove Favorite" : "Add to Favorites") {
            if let title { appState.actions.perform { try await $0.setFavorite(!isFavorite, for: title) } }
        }
        .disabled(title?.canBeFavorite != true)
        Button("Add to Playlist…") { appState.actions.playlistItem = title }
            .disabled(title?.canBeInPlaylist != true)
        Button("Download") {
            if let title { Task { await appState.downloads.choose(title) } }
        }
        .disabled(title.map { !$0.isDownloadable || appState.downloads.record(for: $0.id) != nil } ?? true)
    }
}

private struct PlaybackCommands: View {
    @FocusedValue(\.isPlayerWindow) private var isPlayerWindow
    let appState: AppState
    let player: MacPlayerModel

    var body: some View {
        let controller = appState.nowPlaying.playback
        let isVideo = controller.map { !$0.isMusic } ?? false
        Group {
            Button(controller?.isPlaying == true ? "Pause" : "Play") { controller?.togglePlayback() }
                .keyboardShortcut(key(.space))
            Button("10 Seconds Forward") { controller?.skip(by: MacPlayerModel.skipSeconds) }
                .keyboardShortcut(key(.rightArrow))
            Button("10 Seconds Back") { controller?.skip(by: -MacPlayerModel.skipSeconds) }
                .keyboardShortcut(key(.leftArrow))
            Button("Next") {
                Task {
                    if isVideo { await controller?.playNextEpisode() } else { await controller?.playNext() }
                }
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .disabled(isVideo ? controller?.nextEpisode == nil : controller?.canPlayNext != true)
            Button("Previous") { Task { await controller?.playPrevious() } }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(isVideo || controller?.canPlayPrevious != true)
        }
        .disabled(controller == nil)
        Divider()
        Group {
            Button("Increase Volume") { player.changeVolume(by: 0.1) }
                .keyboardShortcut(.upArrow)
            Button("Decrease Volume") { player.changeVolume(by: -0.1) }
                .keyboardShortcut(.downArrow)
            Button(player.isMuted ? "Turn Sound On" : "Mute") { player.toggleMuted() }
        }
        .disabled(!isVideo)
        Divider()
        Menu("Subtitles") {
            if let controller { SubtitlesMenu(controller: controller, changesSize: !controller.isOnTelevision) }
        }
        .disabled(!isVideo || controller?.offersSubtitles != true)
        Menu("Audio") {
            if let controller { AudioChoices(controller: controller) }
        }
        .disabled(!isVideo || (controller?.playbackPlan?.audioTracks.count ?? 0) < 2)
        Menu("Chapters") {
            if let controller { ChapterChoices(controller: controller) }
        }
        .disabled(!isVideo || controller?.playbackContext.chapters.isEmpty != false)
        Menu("Speed") {
            if let controller { SpeedChoices(controller: controller) }
        }
        .disabled(!isVideo)
        Menu("Video Quality") {
            if let controller { QualityChoices(controller: controller) }
        }
        .disabled(!isVideo || controller?.isLocal != false)
        Menu("Sleep Timer") {
            if let controller { SleepTimerChoices(controller: controller) }
        }
        .disabled(controller == nil)
        Divider()
        Button("Small Window") { player.picture.toggleFloatingWindow() }
            .disabled(!isVideo || !player.picture.canFloat)
    }

    /// Only in the player. In the main window, someone may be typing.
    private func key(_ key: KeyEquivalent) -> KeyboardShortcut? {
        isPlayerWindow == true ? KeyboardShortcut(key, modifiers: []) : nil
    }
}

extension FocusedValues {
    /// The title whose page is open in the window in use.
    @Entry var title: JellyfinItem?
}
