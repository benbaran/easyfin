import SwiftUI

private enum DetailLibraryFilter: Hashable {
    case genre(String)
    case studio(String)
}

struct ItemDetailView: View {
    @Environment(AppState.self) private var appState
    let item: JellyfinItem
    @State private var detailedItem: JellyfinItem?
    @State private var similarItems: [JellyfinItem] = []
    @State private var seasons: [JellyfinItem] = []
    @State private var isShowingPlayer = false
    @State private var isUpdatingState = false
    @State private var isPlayed = false
    @State private var isFavorite = false
    @State private var actionError: String?
    @State private var isPickingPlaylist = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                hero
                VStack(alignment: .leading, spacing: 20) {
                    metadata
                    primaryActions
                    if let overview = displayedItem.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.body)
                            .lineSpacing(5)
                    }
                    metadataSections
                    peopleSection
                    seasonsSection
                    similarSection
                    if let actionError {
                        Label(actionError, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                }
                .padding([.horizontal, .bottom])
            }
        }
        .ignoresSafeArea(edges: .top)
        .task {
            await loadDetails()
        }
        .navigationDestination(for: DetailLibraryFilter.self) { filter in
            switch filter {
            case .genre(let genre):
                ItemListView(
                    title: genre,
                    initialFilters: LibraryFilters(genre: genre)
                )
            case .studio(let studio):
                ItemListView(
                    title: studio,
                    initialFilters: LibraryFilters(studio: studio)
                )
            }
        }
        .onChange(of: isShowingPlayer) { _, isShowing in
            if !isShowing {
                Task { await appState.loadResumeItems() }
                Task { await appState.loadNextUpItems() }
            }
        }
        .fullScreenCover(isPresented: $isPickingPlaylist) {
            PlaylistPickerView(item: displayedItem) {
                actionError = nil
            }
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(
                url: appState.client?.imageURL(
                    for: displayedItem,
                    type: "Backdrop",
                    maxWidth: 1600
                )
            ) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                LinearGradient(
                    colors: [.purple.opacity(0.6), .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: artworkHeight)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.9)],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: artworkHeight)

            Text(displayedItem.name)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
                .padding()
        }
    }

    private var metadata: some View {
        HStack(spacing: 10) {
            if let productionYear = displayedItem.productionYear {
                Text(String(productionYear))
            }
            if let officialRating = displayedItem.officialRating {
                Text(officialRating)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary))
            }
            if let duration = displayedItem.duration {
                Text(duration)
            }
            if let communityRating = displayedItem.communityRating {
                Label(String(format: "%.1f", communityRating), systemImage: "star.fill")
                    .foregroundStyle(.yellow)
            }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var primaryActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if displayedItem.isPlayable, let client = appState.client {
                Button {
                    isShowingPlayer = true
                } label: {
                    Label(hasProgress ? "Resume" : "Play", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: 320)
                }
                .buttonStyle(.borderedProminent)
                .fullScreenCover(isPresented: $isShowingPlayer) {
                    PlayerView(client: client, item: displayedItem)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    Button {
                        Task { await updatePlayed() }
                    } label: {
                        Label(
                            isPlayed ? "Mark Unwatched" : "Mark Watched",
                            systemImage: isPlayed ? "eye.slash" : "checkmark.circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("watchedActionButton")

                    Button {
                        Task { await updateFavorite() }
                    } label: {
                        Label(
                            isFavorite ? "Remove Favorite" : "Add to Favorites",
                            systemImage: isFavorite ? "heart.fill" : "heart"
                        )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("favoriteActionButton")

                    if displayedItem.isPlayable {
                        Button {
                            isPickingPlaylist = true
                        } label: {
                            Label("Add to Playlist", systemImage: "music.note.list")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("addToPlaylistButton")
                    }
                }
            }
            .disabled(isUpdatingState)
        }
    }

    @ViewBuilder
    private var metadataSections: some View {
        if let genres = displayedItem.genres, !genres.isEmpty {
            HStack(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
                    NavigationLink(value: DetailLibraryFilter.genre(genre)) {
                        Text(genre)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.purple.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if let studios = displayedItem.studios, !studios.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Studio")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(studios) { studio in
                        NavigationLink(value: DetailLibraryFilter.studio(studio.name)) {
                            Text(studio.name)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var peopleSection: some View {
        if let people = displayedItem.people, !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("People")
                    .font(.title2.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(people.prefix(10)) { person in
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(.purple.opacity(0.18))
                                    Image(systemName: "person.fill")
                                        .foregroundStyle(.purple)
                                }
                                .frame(width: 72, height: 72)
                                Text(person.name ?? "Unknown")
                                    .font(.footnote.bold())
                                    .lineLimit(1)
                                Text(person.role ?? person.type ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 110)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var seasonsSection: some View {
        if !seasons.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Seasons")
                    .font(.title2.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(seasons) { season in
                            NavigationLink(value: season) {
                                ItemCard(item: season, client: appState.client)
                                    .frame(width: cardWidth)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var similarSection: some View {
        if !similarItems.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("You might also like")
                    .font(.title2.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(similarItems) { similarItem in
                            NavigationLink(value: similarItem) {
                                ItemCard(item: similarItem, client: appState.client)
                                    .frame(width: cardWidth)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var displayedItem: JellyfinItem {
        detailedItem ?? item
    }

    private var hasProgress: Bool {
        (displayedItem.userData?.playbackPositionTicks ?? 0) > 0
    }

    private func loadDetails() async {
        isPlayed = item.userData?.played == true
        isFavorite = item.userData?.isFavorite == true
        guard let client = appState.client else { return }
        do {
            if AppState.isFixtureMode {
                detailedItem = appState.demoDetail(for: item)
                similarItems = appState.demoLibraryItems().filter { $0.id != item.id }
            } else {
                async let detail = client.item(id: item.id)
                async let similar = client.similarItems(to: item.id)
                let resolvedItem = try await detail
                detailedItem = resolvedItem
                similarItems = try await similar
                if resolvedItem.type == "Series" {
                    seasons = try await client.seasons(for: resolvedItem.id)
                } else if let seriesID = resolvedItem.seriesID,
                          resolvedItem.type == "Episode" {
                    seasons = try await client.seasons(for: seriesID)
                }
            }
            isPlayed = displayedItem.userData?.played == true
            isFavorite = displayedItem.userData?.isFavorite == true
            actionError = nil
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func updatePlayed() async {
        guard !isUpdatingState else { return }
        isUpdatingState = true
        defer { isUpdatingState = false }
        do {
            let newValue = !isPlayed
            if !AppState.isFixtureMode, let client = appState.client {
                _ = try await client.setPlayed(newValue, for: displayedItem.id)
            }
            isPlayed = newValue
            actionError = nil
            Task { await appState.loadHome() }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func updateFavorite() async {
        guard !isUpdatingState else { return }
        isUpdatingState = true
        defer { isUpdatingState = false }
        do {
            let newValue = !isFavorite
            if !AppState.isFixtureMode, let client = appState.client {
                _ = try await client.setFavorite(newValue, for: displayedItem.id)
            }
            isFavorite = newValue
            actionError = nil
        } catch {
            actionError = error.localizedDescription
        }
    }

    private var artworkHeight: CGFloat {
#if os(tvOS)
        700
#else
        360
#endif
    }

    private var cardWidth: CGFloat {
#if os(tvOS)
        260
#else
        140
#endif
    }
}
