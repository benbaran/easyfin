import SwiftUI

struct PlaylistView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var playlist: JellyfinItem
    @State private var items: [JellyfinItem] = []
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var isRenaming = false
    @State private var isConfirmingDelete = false

    init(playlist: JellyfinItem) {
        _playlist = State(initialValue: playlist)
    }

    var body: some View {
        Group {
            if isLoading {
                LoadingStateView("Loading playlist...")
            } else if let errorMessage, items.isEmpty {
                PrimaryErrorView(
                    title: "Couldn't load this playlist",
                    message: errorMessage
                ) {
                    Task { await load() }
                }
            } else if items.isEmpty {
                VStack(spacing: 16) {
                    ContentUnavailableView(
                        "This playlist is empty",
                        systemImage: "music.note.list",
                        description: Text("Add a title from its More menu.")
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        Button {
                            appState.play(items[0], queue: items)
                        } label: {
                            Label("Play All", systemImage: "play.fill")
                                .font(.headline)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("play-all-playlist")
                    }

                    Section("Items") {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            Group {
                                if dynamicTypeSize.isAccessibilitySize {
                                    VStack(alignment: .leading, spacing: 8) {
                                        itemLink(item)
                                        HStack(spacing: 14) {
                                            playButton(item)
                                            itemMenu(item, index: index)
                                        }
                                    }
                                } else {
                                    HStack(spacing: 14) {
                                        playButton(item)
                                        itemLink(item)
                                        itemMenu(item, index: index)
                                    }
                                }
                            }
                            .accessibilityIdentifier("playlist-entry-\(item.id)")
                        }
                    }
                }
            }

            if let errorMessage, !items.isEmpty {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .padding()
            }
        }
        .navigationTitle(playlist.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        isRenaming = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button("Delete Playlist", role: .destructive) {
                        isConfirmingDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Playlist options")
                .accessibilityIdentifier("playlist-actions")
            }
        }
        .task { await load() }
        .sheet(isPresented: $isRenaming) {
            PlaylistNameView(
                title: "Rename Playlist",
                buttonTitle: "Save",
                initialName: playlist.name
            ) { name in
                try await appState.renamePlaylist(playlist, named: name)
                playlist = JellyfinItem(
                    id: playlist.id,
                    name: name,
                    type: playlist.type,
                    overview: playlist.overview,
                    productionYear: playlist.productionYear,
                    seriesName: playlist.seriesName,
                    parentIndexNumber: playlist.parentIndexNumber,
                    indexNumber: playlist.indexNumber,
                    seriesID: playlist.seriesID,
                    artists: playlist.artists,
                    album: playlist.album,
                    officialRating: playlist.officialRating,
                    communityRating: playlist.communityRating,
                    genres: playlist.genres,
                    studios: playlist.studios,
                    people: playlist.people,
                    runTimeTicks: playlist.runTimeTicks,
                    imageTags: playlist.imageTags,
                    backdropImageTags: playlist.backdropImageTags,
                    userData: playlist.userData,
                    playlistItemID: playlist.playlistItemID
                )
            }
        }
        .confirmationDialog(
            "Delete \(playlist.name)?",
            isPresented: $isConfirmingDelete
        ) {
            Button("Delete Playlist", role: .destructive) {
                Task {
                    do {
                        try await appState.deletePlaylist(playlist)
                        dismiss()
                    } catch {
                        if let message = appState.presentableMessage(for: error) {
                            errorMessage = message
                        }
                    }
                }
            }
        } message: {
            Text("This removes the playlist, not the media inside it.")
        }
    }

    private func playButton(_ item: JellyfinItem) -> some View {
        Button {
            appState.play(item, queue: items)
        } label: {
            Image(systemName: "play.circle.fill")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(item.name)")
    }

    private func itemLink(_ item: JellyfinItem) -> some View {
        NavigationLink(value: item) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                Text(item.episodeLabel ?? item.duration ?? "Media")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func itemMenu(_ item: JellyfinItem, index: Int) -> some View {
        Menu {
            if index > 0 {
                Button {
                    Task { await move(item, to: index - 1) }
                } label: {
                    Label("Move Up", systemImage: "arrow.up")
                }
            }
            if index < items.count - 1 {
                Button {
                    Task { await move(item, to: index + 1) }
                } label: {
                    Label("Move Down", systemImage: "arrow.down")
                }
            }
            Button(role: .destructive) {
                Task { await remove(item) }
            } label: {
                Label("Remove from Playlist", systemImage: "minus.circle")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More options for \(item.name)")
        .accessibilityIdentifier("playlist-entry-menu-\(index)")
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await appState.playlistItems(playlist)
            errorMessage = nil
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
        }
    }

    private func remove(_ item: JellyfinItem) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await appState.remove(item, from: playlist)
            items.removeAll { $0.id == item.id }
            errorMessage = nil
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
        }
    }

    private func move(_ item: JellyfinItem, to index: Int) async {
        guard !isWorking, let currentIndex = items.firstIndex(of: item) else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await appState.move(item, in: playlist, to: index)
            let moved = items.remove(at: currentIndex)
            items.insert(moved, at: index)
            errorMessage = nil
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
        }
    }
}

struct PlaylistNameView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let title: String
    let buttonTitle: String
    let initialName: String
    let onSave: (String) async throws -> Void
    @State private var name: String
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(
        title: String,
        buttonTitle: String,
        initialName: String = "",
        onSave: @escaping (String) async throws -> Void
    ) {
        self.title = title
        self.buttonTitle = buttonTitle
        self.initialName = initialName
        self.onSave = onSave
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Playlist Name") {
                    TextField("e.g. Family Night", text: $name)
                        .disabled(isSaving)
                        .accessibilityIdentifier("playlistNameField")
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle(title)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                        .accessibilityIdentifier("cancelPlaylistButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        HStack {
                            if isSaving {
                                ProgressView()
                            }
                            Text(isSaving ? "Saving..." : buttonTitle)
                        }
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                    .accessibilityIdentifier("savePlaylistButton")
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(name.trimmingCharacters(in: .whitespacesAndNewlines))
            dismiss()
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
        }
    }
}

struct PlaylistPickerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let item: JellyfinItem
    let onAdded: (String) -> Void
    @State private var addingPlaylistID: String?
    @State private var errorMessage: String?
    @State private var isCreatingPlaylist = false

    var body: some View {
        List {
            Section {
                Button {
                    isCreatingPlaylist = true
                } label: {
                    Label("New Playlist", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("new-playlist-from-picker")
            }

            Section("Choose a Playlist") {
                if appState.playlists.isEmpty {
                    Text("Create your first playlist above.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.playlists) { playlist in
                        Button {
                            Task { await add(to: playlist) }
                        } label: {
                            Label(playlist.name, systemImage: "music.note.list")
                        }
                        .disabled(addingPlaylistID != nil)
                        .accessibilityIdentifier("pick-playlist-\(playlist.id)")
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
            }
        }
        .navigationTitle("Add to Playlist")
        .sheet(isPresented: $isCreatingPlaylist) {
            PlaylistNameView(title: "New Playlist", buttonTitle: "Create") { name in
                try await appState.createPlaylist(named: name)
            }
        }
    }

    private func add(to playlist: JellyfinItem) async {
        addingPlaylistID = playlist.id
        defer { addingPlaylistID = nil }
        do {
            try await appState.add(item, to: playlist)
            onAdded(playlist.name)
            dismiss()
        } catch {
            if let message = appState.presentableMessage(for: error) {
                errorMessage = message
            }
        }
    }
}
