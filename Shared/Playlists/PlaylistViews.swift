import CinewispCore
import SwiftUI

struct PlaylistView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.navigationPath) private var navigationPath
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric private var textScale: CGFloat = 1
    @State private var model: PlaylistPageModel
    @State private var isRenaming = false
    @State private var isAddingTitles = false
    @State private var isConfirmingDelete = false

    init(playlist: JellyfinItem) {
        _model = State(initialValue: PlaylistPageModel(playlist: playlist))
    }

    var body: some View {
        Group {
            if model.isLoading {
                LoadingStateView("Loading playlist…")
            } else if let errorMessage = model.errorMessage, model.items.isEmpty {
                PrimaryErrorView(
                    title: "Couldn't load this playlist",
                    message: errorMessage
                ) {
                    Task { await model.load(appState: appState) }
                }
            } else if model.items.isEmpty {
                MessageView(
                    "This playlist is empty",
                    systemImage: Style.playlistSymbol,
                    message: "Add movies, shows, or music to watch or listen to in order."
                ) {
                    Button {
                        isAddingTitles = true
                    } label: {
                        Label("Add Titles", systemImage: "plus")
                            .actionLabel()
                    }
                    .prominentButton()
                    .accessibilityIdentifier("add-titles")
                }
            } else {
                PageList(showsTitles: true) {
                    ListActions(actions: listActions)

                    Section {
                        ForEach(Array(model.items.enumerated()), id: \.element.entryID) { index, item in
                            Group {
                                if dynamicTypeSize.isAccessibilitySize {
                                    VStack(alignment: .leading, spacing: Style.tightSpacing) {
                                        playButton(item)
                                        itemMenu(item, index: index)
                                    }
                                } else {
                                    HStack(spacing: Style.rowSpacing) {
                                        playButton(item)
                                        itemMenu(item, index: index)
                                    }
                                }
                            }
                            .accessibilityIdentifier("playlist-entry-\(item.id)")
                        }
                    }
                }
                .alignedRows()
                // Part of the list, because everything below would otherwise be added once for each.
                .safeAreaInset(edge: .bottom) {
                    if let errorMessage = model.errorMessage {
                        MessageLabel(message: errorMessage)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(.regularMaterial)
                    }
                }
            }
        }
        .screenTitle(model.playlist.name) {
            Menu {
                Button {
                    isRenaming = true
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                    isConfirmingDelete = true
                }
            } label: {
#if os(tvOS)
                // An icon would be hard to recognize from the sofa.
                Text("Options")
#else
                Label("Playlist options", systemImage: "ellipsis")
#endif
            }
            .accessibilityLabel("Playlist options")
            .accessibilityIdentifier("playlist-actions")
        }
        .loadsPage { await model.load(appState: appState) }
        .popup(isPresented: $isAddingTitles) {
            Task { await model.load(appState: appState) }
        } content: {
            PlaylistAddView(playlist: model.playlist, items: model.items)
        }
        .renamePlaylistPrompt(isPresented: $isRenaming, currentName: model.playlist.name) { name in
            try await model.rename(to: name, appState: appState)
        }
        .alert(
            "Delete “\(model.playlist.name)”?",
            isPresented: $isConfirmingDelete
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task {
                    if await model.delete(appState: appState) {
                        dismiss()
                    }
                }
            }
        } message: {
            Text("The movies, shows, and music in it stay in your library.")
        }
    }

    private var listActions: [ListAction] {
        var actions = [ListAction("Play All", systemImage: "play.fill", identifier: "play-all-playlist") {
            appState.nowPlaying.play(model.items[0], queue: model.items)
        }]
        // The player can only turn shuffle off again for music.
        if model.items.count > 1, model.items.allSatisfy(\.isSong), let first = model.items.randomElement() {
            actions.append(ListAction("Shuffle", systemImage: "shuffle", identifier: "shuffle-playlist") {
                appState.nowPlaying.play(first, queue: model.items, isShuffled: true)
            })
        }
        actions.append(ListAction("Add Titles", systemImage: "plus", identifier: "add-titles") {
            isAddingTitles = true
        })
        return actions
    }

    /// The whole row plays, like a song or a download. Its page is in the menu.
    private func playButton(_ item: JellyfinItem) -> some View {
        Button {
            appState.nowPlaying.play(item, queue: model.items)
        } label: {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.tightSpacing))
                : AnyLayout(HStackLayout(spacing: Style.rowSpacing))
            layout {
                picture(of: item)
                VStack(alignment: .leading, spacing: Style.tightSpacing) {
                    Text(item.name)
                        .foregroundStyle(.primary)
                    if let details = item.episodeLabel ?? item.duration {
                        Text(details)
                            .font(.subheadline)
                            .foregroundStyle(Style.detail)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape([.interaction, .accessibility], Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(item.name)")
        .accessibilityValue(item.spokenEpisodeLabel ?? item.spokenDuration ?? "")
    }

    private func picture(of item: JellyfinItem) -> some View {
        // Grows a little with large text, so it stays easy to see.
        let height = Style.thumbnailSize * min(textScale, 1.5)
        return AuthenticatedArtworkImage(
            client: appState.client, item: item, type: item.isSong ? "Primary" : "Wide", maxWidth: 400
        )
        .frame(width: item.isSong ? height : height * 16 / 9, height: height)
        .background(Style.artworkBackground)
        .overlay {
            Image(systemName: "play.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .black.opacity(0.5))
        }
        .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius / 2))
    }

    private func itemMenu(_ item: JellyfinItem, index: Int) -> some View {
        Menu {
            if let navigationPath, item.hasDetails, item.type != "Audio" {
                Button {
                    navigationPath.wrappedValue.append(item)
                } label: {
                    Label("Show Details", systemImage: "info.circle")
                }
            }
            if model.canMove(item, .up) {
                Button {
                    Task { await model.move(item, .up, appState: appState) }
                } label: {
                    Label("Move Up", systemImage: "arrow.up")
                }
            }
            if model.canMove(item, .down) {
                Button {
                    Task { await model.move(item, .down, appState: appState) }
                } label: {
                    Label("Move Down", systemImage: "arrow.down")
                }
            }
            Button(role: .destructive) {
                Task { await model.remove(item, appState: appState) }
            } label: {
                Label("Remove from Playlist", systemImage: "minus.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Style.detail)
                .frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
                .contentShape([.interaction, .accessibility], Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More options for \(item.name)")
        .accessibilityIdentifier("playlist-entry-menu-\(index)")
    }
}

/// Asks for a playlist's name in a small popup, like Apple's own apps do.
private struct PlaylistNamePrompt: ViewModifier {
    @Environment(AppState.self) private var appState
    @Binding var isPresented: Bool
    let title: String
    let buttonTitle: String
    let initialName: String
    let onSave: (String) async throws -> Void
    @State private var name: String
    @State private var errorMessage: String?

    init(
        isPresented: Binding<Bool>,
        title: String,
        buttonTitle: String,
        initialName: String,
        onSave: @escaping (String) async throws -> Void
    ) {
        _isPresented = isPresented
        self.title = title
        self.buttonTitle = buttonTitle
        self.initialName = initialName
        self.onSave = onSave
        _name = State(initialValue: initialName)
    }

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: $isPresented) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) { name = initialName }
                Button(buttonTitle) {
                    Task { await save() }
                }
                .disabled(trimmedName.isEmpty)
            }
            .alert("That didn't work", isPresented: isPresent($errorMessage), presenting: errorMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            .onChange(of: initialName) { _, newName in name = newName }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() async {
        guard !trimmedName.isEmpty else { return }
        do {
            try await onSave(trimmedName)
            name = initialName
        } catch {
            // The name stays, so trying again doesn't mean typing it again.
            errorMessage = appState.handleFailure(error)
        }
    }
}

extension View {
    func newPlaylistPrompt(isPresented: Binding<Bool>, playlists: PlaylistsModel) -> some View {
        modifier(PlaylistNamePrompt(isPresented: isPresented, title: "New Playlist", buttonTitle: "Create", initialName: "") {
            try await playlists.create(named: $0)
        })
    }

    func renamePlaylistPrompt(
        isPresented: Binding<Bool>,
        currentName: String,
        onSave: @escaping (String) async throws -> Void
    ) -> some View {
        modifier(PlaylistNamePrompt(
            isPresented: isPresented, title: "Rename Playlist", buttonTitle: "Save", initialName: currentName, onSave: onSave
        ))
    }
}

/// Chooses a playlist for a title. A checkmark shows that it worked, then this closes by itself.
struct PlaylistPickerView: View {
    /// Long enough to notice the checkmark.
    private static let confirmationPause = Duration.milliseconds(600)

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let item: JellyfinItem
    @State private var addingPlaylistID: String?
    @State private var addedPlaylistID: String?
    @State private var errorMessage: String?
    @State private var isCreatingPlaylist = false

    var body: some View {
        NavigationStack {
            PageList {
                if let errorMessage {
                    MessageLabel(message: errorMessage)
                }
                Section {
                    Button {
                        isCreatingPlaylist = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                    }
                    .accessibilityIdentifier("new-playlist-from-picker")
                    ForEach(appState.playlists.all) { playlist in
                        Button {
                            Task { await add(to: playlist) }
                        } label: {
                            HStack {
                                Label(playlist.name, systemImage: Style.playlistSymbol)
                                Spacer(minLength: 0)
                                if addedPlaylistID == playlist.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                        .accessibilityLabel("Added")
                                }
                            }
                        }
                        .disabled(addingPlaylistID != nil)
                        .accessibilityIdentifier("pick-playlist-\(playlist.id)")
                    }
                }
            }
            .alignedRows()
            .screenTitle("Add to Playlist")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancelPlaylistPicker")
                }
            }
            .newPlaylistPrompt(isPresented: $isCreatingPlaylist, playlists: appState.playlists)
        }
        .shortSheet()
    }

    private func add(to playlist: JellyfinItem) async {
        addingPlaylistID = playlist.id
        defer { addingPlaylistID = nil }
        do {
            try await appState.playlists.add(item, to: playlist)
            addedPlaylistID = playlist.id
            errorMessage = nil
            try? await Task.sleep(for: Self.confirmationPause)
            dismiss()
        } catch {
            if let message = appState.handleFailure(error) {
                errorMessage = message
            }
        }
    }
}
