import SwiftUI

private enum DetailLibraryFilter: Hashable {
    case genre(String)
    case studio(String)
}

struct ItemDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(tvOS)
    @FocusState private var isPlayActionFocused: Bool
#endif
    let item: JellyfinItem
    @State private var detailedItem: JellyfinItem?
    @State private var similarItems: [JellyfinItem] = []
    @State private var seasons: [JellyfinItem] = []
    @State private var isUpdatingState = false
    @State private var isPlayed = false
    @State private var isFavorite = false
    @State private var showsMoreActions = false
    @State private var actionError: String?
    @State private var actionNotice: String?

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
                        VStack(alignment: .leading, spacing: 8) {
                            Label(actionError, systemImage: "exclamationmark.circle")
                                .foregroundStyle(.red)
                            Button("Try Again") {
                                Task { await loadDetails() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    if let actionNotice {
                        Label(actionNotice, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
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
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                LinearGradient(
                    colors: [.purple.opacity(0.6), .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                AuthenticatedArtworkImage(
                    client: appState.client,
                    item: displayedItem,
                    type: "Backdrop",
                    maxWidth: 1600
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
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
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
            if displayedItem.isPlayable, appState.client != nil {
                Button {
                    appState.play(displayedItem)
                } label: {
                    Label(hasProgress ? "Resume" : "Play", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: 320)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
#if os(tvOS)
                .focused($isPlayActionFocused)
                .defaultFocus($isPlayActionFocused, true)
#endif
            }

            Button {
                showsMoreActions.toggle()
            } label: {
                Label(
                    showsMoreActions ? "Show Less" : "More",
                    systemImage: showsMoreActions ? "chevron.up" : "ellipsis"
                )
                .frame(maxWidth: 320)
                .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("moreItemActionsButton")
            .accessibilityValue(showsMoreActions ? "Expanded" : "Collapsed")

            if showsMoreActions {
                secondaryActions
                    .disabled(isUpdatingState)
            }
        }
    }

    @ViewBuilder
    private var secondaryActions: some View {
#if os(tvOS)
        HStack(spacing: 12) {
            secondaryActionButtons
        }
#else
        VStack(spacing: 12) {
            secondaryActionButtons
        }
#endif
    }

    @ViewBuilder
    private var secondaryActionButtons: some View {
        Button {
            Task { await updatePlayed() }
        } label: {
            Label(
                isPlayed ? "Mark Unwatched" : "Mark Watched",
                systemImage: isPlayed ? "eye.slash" : "checkmark.circle"
            )
            .frame(maxWidth: actionButtonWidth)
            .frame(minHeight: 44)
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
            .frame(maxWidth: actionButtonWidth)
            .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("favoriteActionButton")

        if displayedItem.isPlayable {
            NavigationLink {
                PlaylistPickerView(item: displayedItem) {
                    actionNotice = "Added to \($0)"
                    actionError = nil
                }
            } label: {
                Label("Add to Playlist", systemImage: "music.note.list")
                    .frame(maxWidth: actionButtonWidth)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("addToPlaylistButton")
        }
    }

    private var actionButtonWidth: CGFloat? {
#if os(tvOS)
        280
#else
        .infinity
#endif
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
            if let message = appState.presentableMessage(for: error) {
                actionError = message
            }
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
            if let message = appState.presentableMessage(for: error) {
                actionError = message
            }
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
            if let message = appState.presentableMessage(for: error) {
                actionError = message
            }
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
