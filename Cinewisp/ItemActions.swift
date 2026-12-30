import CinewispCore
import Observation
import SwiftUI

/// Marks titles as watched or favorite from any screen, and tells the others so they stay up to date.
@MainActor
@Observable
final class ItemActions {
    /// The latest change. Screens apply it to what they already show.
    private(set) var latestChange: ItemChange?
    var errorMessage: String?
    /// The title someone is adding to a playlist.
    var playlistItem: JellyfinItem?
    /// The title someone asked to take out of Continue Watching.
    var removalItem: JellyfinItem?

    /// Tells the parts of the app that keep their own copy of a title.
    @ObservationIgnored var onChange: (ItemChange) -> Void = { _ in }

    private let account: AccountModel
    private let home: HomeModel

    init(account: AccountModel, home: HomeModel) {
        self.account = account
        self.home = home
    }

    func setPlayed(_ isPlayed: Bool, for item: JellyfinItem) async throws {
        try await update(item) { data in
            UserData(playbackPositionTicks: 0, played: isPlayed, playedPercentage: 0, isFavorite: data?.isFavorite)
        } on: {
            try await $0.setPlayed(isPlayed, for: item.id)
        }
        // Watching something changes what comes next.
        Task { await home.load() }
    }

    func setFavorite(_ isFavorite: Bool, for item: JellyfinItem) async throws {
        try await update(item) { data in
            UserData(
                playbackPositionTicks: data?.playbackPositionTicks,
                played: data?.played,
                playedPercentage: data?.playedPercentage,
                isFavorite: isFavorite
            )
        } on: {
            try await $0.setFavorite(isFavorite, for: item.id)
        }
    }

    func removeFromContinueWatching(_ item: JellyfinItem) async throws {
        try await update(item) { data in
            UserData(playbackPositionTicks: 0, played: data?.played, playedPercentage: 0, isFavorite: data?.isFavorite)
        } on: {
            try await $0.forgetPosition(of: item.id)
        }
        Task { await home.load() }
    }

    /// Reads where someone stopped, after watching.
    func refresh(_ item: JellyfinItem) async {
        guard AppState.samples == nil, let client = account.client,
              let userData = try? await client.item(id: item.id).userData,
              account.client?.session == client.session else { return }
        publish(ItemChange(itemID: item.id, userData: userData))
    }

    /// Does something chosen from a menu, where there's no room to explain a problem.
    func perform(_ action: @escaping @MainActor (ItemActions) async throws -> Void) {
        Task {
            do {
                try await action(self)
            } catch {
                errorMessage = account.presentableMessage(for: error)
            }
        }
    }

    func clear() {
        latestChange = nil
        errorMessage = nil
        playlistItem = nil
        removalItem = nil
    }

    private func update(
        _ item: JellyfinItem,
        sample: (UserData?) -> UserData,
        on server: @MainActor (JellyfinClient) async throws -> UserData
    ) async throws {
        let userData: UserData
        if let samples = AppState.samples {
            userData = sample(item.userData)
            samples.update(userData, for: item)
        } else {
            guard let client = account.client else { return }
            userData = try await server(client)
        }
        publish(ItemChange(itemID: item.id, userData: userData))
    }

    private func publish(_ change: ItemChange) {
        latestChange = change
        onChange(change)
        home.apply(change)
    }
}

/// What someone can do with a title when they press and hold its picture.
private struct ItemMenu: ViewModifier {
    @Environment(AppState.self) private var appState
    let item: JellyfinItem
    let isInContinueWatching: Bool
    let showDetails: (() -> Void)?

    func body(content: Content) -> some View {
        content
#if os(tvOS)
            .onPlayPauseCommand(perform: playCommand)
#endif
            .contextMenu { choices }
    }

#if os(tvOS)
    /// The remote's Play button starts the highlighted title. Music that's playing keeps the button for itself.
    private var playCommand: (() -> Void)? {
        guard appState.minimizedPlayback == nil, item.type != "Audio", item.isPlayable || item.type == "Series" else { return nil }
        return { appState.playFromCard(item) }
    }
#endif

    @ViewBuilder
    private var choices: some View {
        if item.isPlayable, item.type != "Audio" {
            Button {
                appState.play(item)
            } label: {
                Label(item.hasProgress ? "Resume" : "Play", systemImage: "play.fill")
            }
            if item.hasProgress {
                Button {
                    appState.play(item, fromBeginning: true)
                } label: {
                    Label("Start from Beginning", systemImage: "arrow.counterclockwise")
                }
            }
        }
        if let showDetails {
            Button(action: showDetails) {
                Label("Show Details", systemImage: "info.circle")
            }
        }
        if item.canBeWatched {
            let isPlayed = item.userData?.played == true
            Button {
                appState.actions.perform { try await $0.setPlayed(!isPlayed, for: item) }
            } label: {
                Label(
                    isPlayed ? "Mark Unwatched" : "Mark Watched",
                    systemImage: isPlayed ? "eye.slash" : "checkmark.circle"
                )
            }
        }
        if item.canBeFavorite {
            let isFavorite = item.userData?.isFavorite == true
            Button {
                appState.actions.perform { try await $0.setFavorite(!isFavorite, for: item) }
            } label: {
                Label(
                    isFavorite ? "Remove Favorite" : "Add to Favorites",
                    systemImage: isFavorite ? "heart.slash" : "heart"
                )
            }
        }
        if item.canBeInPlaylist {
            Button {
                appState.actions.playlistItem = item
            } label: {
                Label("Add to Playlist", systemImage: "text.badge.plus")
            }
        }
#if !os(tvOS)
        DownloadMenuItem(item: item)
#endif
        if isInContinueWatching {
            Button(role: .destructive) {
                appState.actions.removalItem = item
            } label: {
                Label("Remove from Continue Watching", systemImage: "minus.circle")
            }
        }
    }
}

/// Questions and problems that follow from a title's menu, shown over whichever screen it was on.
private struct ItemActionPrompts: ViewModifier {
    @Environment(AppState.self) private var appState
    @Bindable var actions: ItemActions

    func body(content: Content) -> some View {
        content
            // On a Mac, what opens over all tabs doesn't get this by itself, and the app would crash.
            .popup(item: $actions.playlistItem) { PlaylistPickerView(item: $0).environment(appState) }
            .alert(
                "Remove from Continue Watching?",
                isPresented: isPresent($actions.removalItem),
                presenting: actions.removalItem
            ) { item in
                Button("Remove", role: .destructive) {
                    actions.perform { try await $0.removeFromContinueWatching(item) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text("“\(item.name)” will start from the beginning next time.")
            }
            .alert("That didn't work", isPresented: isPresent($actions.errorMessage), presenting: actions.errorMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }
}

extension View {
    /// Adds the press-and-hold menu to a title's card.
    func itemMenu(
        _ item: JellyfinItem,
        isInContinueWatching: Bool = false,
        showDetails: (() -> Void)? = nil
    ) -> some View {
        modifier(ItemMenu(item: item, isInContinueWatching: isInContinueWatching, showDetails: showDetails))
    }

    func itemActionPrompts(for actions: ItemActions) -> some View {
        modifier(ItemActionPrompts(actions: actions))
    }

    /// Keeps a list's marks right after something changes on another screen.
    func updates(_ pager: ItemPager, from actions: ItemActions) -> some View {
        onChange(of: actions.latestChange) { _, change in
            if let change {
                pager.apply(change)
            }
        }
    }
}
