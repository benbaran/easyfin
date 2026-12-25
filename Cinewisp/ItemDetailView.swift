import SwiftUI

private enum DetailLibraryFilter: Hashable {
    case genre(String)
    case studio(String)

    var title: String {
        switch self {
        case .genre(let title), .studio(let title): title
        }
    }
}

struct ItemDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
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
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                hero
                VStack(alignment: .leading, spacing: Style.spacing) {
                    if dynamicTypeSize.isAccessibilitySize {
                        // Over the picture, a very large title would run into the Back button.
                        title
                    }
                    metadata
                    primaryActions
                    messages
                    if let overview = displayedItem.overview, !overview.isEmpty {
                        Text(overview)
                    }
                    metadataSections
                }
                .padding(.horizontal)
                peopleSection
                cardRow("Seasons", seasons)
                cardRow("You might also like", similarItems)
            }
            .padding(.bottom)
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

    @ViewBuilder
    private var messages: some View {
        if let actionError {
            VStack(alignment: .leading, spacing: Style.spacing) {
                MessageLabel(message: actionError)
                Button("Try Again") {
                    Task { await loadDetails() }
                }
                .buttonStyle(.bordered)
            }
        }
        if let actionNotice {
            MessageLabel(message: actionNotice, isError: false)
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                Style.artworkBackground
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

            if !dynamicTypeSize.isAccessibilitySize {
                title
                    .foregroundStyle(.white)
                    .padding()
            }
        }
    }

    private var title: some View {
        Text(displayedItem.name)
            .font(.title.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var metadata: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.spacing))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
        return layout {
            if let productionYear = displayedItem.productionYear {
                Text(String(productionYear))
            }
            if let officialRating = displayedItem.officialRating {
                Text(officialRating)
                    .padding(.horizontal, Style.tightSpacing * 2)
                    .padding(.vertical, Style.tightSpacing / 2)
                    .overlay(RoundedRectangle(cornerRadius: Style.tightSpacing).stroke(Style.detail))
            }
            if let duration = displayedItem.duration {
                Text(duration)
            }
            if let communityRating = displayedItem.communityRating {
                Label(String(format: "%.1f", communityRating), systemImage: "star.fill")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Style.detail)
    }

    @ViewBuilder
    private var primaryActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.spacing))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
        layout {
            if displayedItem.isPlayable, appState.client != nil {
                Button {
                    appState.play(displayedItem)
                } label: {
                    Label(hasProgress ? "Resume" : "Play", systemImage: "play.fill")
                        .actionLabel()
                }
                .prominentButton()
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
                .actionLabel()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("moreItemActionsButton")
            .accessibilityValue(showsMoreActions ? "Expanded" : "Collapsed")
        }
        if showsMoreActions {
            secondaryActions
                .disabled(isUpdatingState)
        }
    }

    private var secondaryActions: some View {
        let layout = hasRoomForActionRow
            ? AnyLayout(HStackLayout(spacing: Style.spacing))
            : AnyLayout(VStackLayout(spacing: Style.spacing))
        return layout {
            secondaryActionButtons
        }
    }

    private var hasRoomForActionRow: Bool {
#if os(tvOS)
        true
#else
        horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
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
            .actionLabel()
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
            .actionLabel()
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
                    .actionLabel()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("addToPlaylistButton")
        }
    }

    @ViewBuilder
    private var metadataSections: some View {
        let filters = (displayedItem.genres ?? []).map(DetailLibraryFilter.genre)
            + (displayedItem.studios ?? []).map { .studio($0.name) }
        if !filters.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Style.spacing) {
                    ForEach(filters, id: \.self) { filter in
                        NavigationLink(value: filter) {
                            Text(filter.title)
                                .font(.subheadline)
                                .frame(minHeight: Style.buttonHeight)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    @ViewBuilder
    private var peopleSection: some View {
        if let people = displayedItem.people, !people.isEmpty {
            CardRow(title: "People") {
                ForEach(people.prefix(10)) { person in
                    VStack(alignment: .leading) {
                        Text(person.name ?? "Unknown")
                            .font(.subheadline.weight(.semibold))
                        Text(person.role ?? person.type ?? "")
                            .font(.caption)
                            .foregroundStyle(Style.detail)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private func cardRow(_ title: String, _ items: [JellyfinItem]) -> some View {
        if !items.isEmpty {
            CardRow(title: title) {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        MediaCard(item: item, client: appState.client)
                    }
                    .cardButton()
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
            if let samples = AppState.samples {
                detailedItem = samples.details(for: item)
                similarItems = samples.similarItems(to: item)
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
            if AppState.samples == nil, let client = appState.client {
                _ = try await client.setPlayed(newValue, for: displayedItem.id)
            }
            isPlayed = newValue
            actionError = nil
            Task { await appState.home.load() }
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
            if AppState.samples == nil, let client = appState.client {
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
        480
#else
        240
#endif
    }
}
