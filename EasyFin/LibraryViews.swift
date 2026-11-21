import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var itemToResume: JellyfinItem?
    @State private var isCreatingPlaylist = false

    var body: some View {
        NavigationStack {
            Group {
                if appState.libraries.isEmpty, let error = appState.errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                        Text("Library unavailable")
                            .font(.headline)
                        Text(error)
                            .foregroundStyle(.secondary)
                        Button("Try Again") {
                            Task { await appState.loadLibraries() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else if appState.libraries.isEmpty {
                    ProgressView("Loading libraries...")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: homeSectionSpacing) {
                            if !appState.resumeItems.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Continue Watching")
                                        .font(.title2.bold())
                                        .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.resumeItems) { item in
                                                Button {
                                                    itemToResume = item
                                                } label: {
                                                    ResumeItemCard(item: item, client: appState.client)
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("library-\(item.id)")
                                                .accessibilityIdentifier("continue-watching-\(item.id)")
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Continue Watching")
                                        .font(.title2.bold())
                                    Text("Start something, and you can pick up here.")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal)
                            }

                            if !appState.nextUpItems.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Next Up")
                                        .font(.title2.bold())
                                        .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.nextUpItems) { item in
                                                Button {
                                                    itemToResume = item
                                                } label: {
                                                    ResumeItemCard(
                                                        item: item,
                                                        client: appState.client,
                                                        isNextUp: true,
                                                        showsProgress: false
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("item-\(item.id)")
                                                .accessibilityIdentifier("next-up-\(item.id)")
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Next Up")
                                        .font(.title2.bold())
                                    Text("New episodes will appear here after you watch a series.")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal)
                            }

                            if !appState.latestItems.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    HStack {
                                        Text("Recently Added")
                                            .font(.title2.bold())
                                        Spacer()
                                        NavigationLink {
                                            ItemListView(
                                                title: "Recently Added",
                                                initialFilters: LibraryFilters(sort: .recent)
                                            )
                                        } label: {
                                            Text("See All")
                                        }
                                        .accessibilityIdentifier("see-all-recent")
                                    }
                                    .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.latestItems) { item in
                                                Button {
                                                    itemToResume = item
                                                } label: {
                                                    ResumeItemCard(
                                                        item: item,
                                                        client: appState.client,
                                                        showsProgress: false,
                                                        badgeText: "New"
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("recently-added-\(item.id)")
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            }

                            if !appState.recommendedItems.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Recommended for You")
                                        .font(.title2.bold())
                                        .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.recommendedItems) { item in
                                                Button {
                                                    itemToResume = item
                                                } label: {
                                                    ResumeItemCard(
                                                        item: item,
                                                        client: appState.client,
                                                        showsProgress: false
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("recommended-\(item.id)")
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            }

                            if !appState.featuredCollections.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    HStack {
                                        Text("Collections")
                                            .font(.title2.bold())
                                        Spacer()
                                        NavigationLink {
                                            ItemListView(
                                                title: "Collections",
                                                initialFilters: LibraryFilters(collectionsOnly: true)
                                            )
                                        } label: {
                                            Text("See All")
                                        }
                                        .accessibilityIdentifier("see-all-collections")
                                    }
                                    .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.featuredCollections) { collection in
                                                NavigationLink(value: collection) {
                                                    ResumeItemCard(
                                                        item: collection,
                                                        client: appState.client,
                                                        showsProgress: false,
                                                        badgeText: "Collection"
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("collection-\(collection.id)")
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 16) {
                                            HStack {
                                                Text("Playlists")
                                                    .font(.title2.bold())
                                                Spacer()
                                                Button {
                                                    isCreatingPlaylist = true
                                                } label: {
                                                    Label("New Playlist", systemImage: "plus")
                                                }
                                                .accessibilityIdentifier("new-playlist-button")
                                            }
                                            .padding(.horizontal)

                                            if appState.playlists.isEmpty {
                                                Text("Keep favorite videos together in one place.")
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal)
                                            } else {
                                                ScrollView(.horizontal, showsIndicators: false) {
                                                    LazyHStack(spacing: railSpacing) {
                                                        ForEach(appState.playlists) { playlist in
                                                            NavigationLink(value: playlist) {
                                                                ResumeItemCard(
                                                                    item: playlist,
                                                                    client: appState.client,
                                                                    showsProgress: false,
                                                                    badgeText: "Playlist"
                                                                )
                                                            }
                                                            .buttonStyle(.plain)
                                                            .accessibilityIdentifier("playlist-\(playlist.id)")
                                                        }
                                                    }
                                                    .padding(.horizontal)
                                                }
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 16) {
                                Text("Your Libraries")
                                    .font(.title2.bold())
                                    .padding(.horizontal)
                                LazyVGrid(columns: columns, spacing: 24) {
                                    ForEach(appState.libraries) { item in
                                        NavigationLink(value: item) {
                                            ItemCard(item: item, client: appState.client)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("library-\(item.id)")
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("Home")
            .navigationDestination(for: JellyfinItem.self) { item in
                if item.isPlaylist {
                    PlaylistView(playlist: item)
                } else if item.isPlayable {
                    ItemDetailView(item: item)
                } else {
                    ItemListView(title: item.name, parentID: item.id)
                }
            }
            .refreshable {
                await appState.loadHome()
            }
        }
        .task {
            if appState.libraries.isEmpty ||
                appState.resumeItems.isEmpty ||
                appState.nextUpItems.isEmpty ||
                appState.latestItems.isEmpty {
                await appState.loadHome()
            }
        }
        .fullScreenCover(item: $itemToResume) { item in
            if let client = appState.client {
                PlayerView(client: client, item: item)
            }
        }
        .sheet(isPresented: $isCreatingPlaylist) {
            PlaylistNameView(
                title: "New Playlist",
                buttonTitle: "Create"
            ) { name in
                try await appState.createPlaylist(named: name)
            }
        }
        .onChange(of: itemToResume) { _, newValue in
            if newValue == nil {
                Task { await appState.loadResumeItems() }
                Task { await appState.loadNextUpItems() }
            }
        }
    }

    private var columns: [GridItem] {
#if os(tvOS)
        [GridItem(.adaptive(minimum: 320), spacing: 32)]
#else
        [GridItem(.adaptive(minimum: 150), spacing: 18)]
#endif
    }

    private var railSpacing: CGFloat {
#if os(tvOS)
        36
#else
        16
#endif
    }

    private var homeSectionSpacing: CGFloat {
#if os(tvOS)
        64
#else
        32
#endif
    }
}

private struct ResumeItemCard: View {
    @Environment(\.isFocused) private var isFocused
    let item: JellyfinItem
    let client: JellyfinClient?
    var isNextUp = false
    var showsProgress = true
    var badgeText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: client?.imageURL(for: item, type: "Backdrop", maxWidth: backdropWidth)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    LinearGradient(colors: [.purple.opacity(0.45), .black], startPoint: .top, endPoint: .bottom)
                }
                .frame(width: cardWidth, height: cardHeight)
                .clipped()

                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                    .frame(width: cardWidth, height: cardHeight)

                Image(systemName: "play.circle.fill")
                    .font(.system(size: playIconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
                    .padding(playIconPadding)

                if showsProgress {
                    progressBar
                } else if let badge = badgeText ?? (isNextUp ? "Next episode" : nil) {
                    Text(badge)
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.thinMaterial, in: Capsule())
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))

            VStack(alignment: .leading, spacing: 4) {
                if let episodeLabel = item.episodeLabel {
                    Text(episodeLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(item.name)
                    .font(.headline)
                    .lineLimit(2)
                if let remainingDuration = showsProgress ? item.remainingDuration : item.duration {
                    Text(remainingDuration)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: cardWidth, alignment: .leading)
        .scaleEffect(tvFocusScale)
        .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: isFocused ? 24 : 0)
        .animation(.easeOut(duration: 0.2), value: isFocused)
    }

    private var progressBar: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.white.opacity(0.28))
                .frame(height: 5)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(.purple)
                        .frame(
                            width: geometry.size.width * progress,
                            height: 5
                        )
                }
        }
        .frame(height: 5)
    }

    private var progress: CGFloat {
        CGFloat(min(max(item.userData?.playedPercentage ?? 0, 0), 100) / 100)
    }

    private var cardWidth: CGFloat {
#if os(tvOS)
        420
#else
        300
#endif
    }

    private var cardHeight: CGFloat {
        cardWidth * 9 / 16
    }

    private var backdropWidth: Int {
        Int(cardWidth * 2)
    }

    private var playIconSize: CGFloat {
#if os(tvOS)
        44
#else
        34
#endif
    }

    private var playIconPadding: CGFloat {
#if os(tvOS)
        24
#else
        14
#endif
    }

    private var tvFocusScale: CGFloat {
#if os(tvOS)
        isFocused ? 1.06 : 1
#else
        1
#endif
    }
}

struct ItemListView: View {
    @Environment(AppState.self) private var appState
    let title: String
    let parentID: String?
    let initialFilters: LibraryFilters
    @State private var items: [JellyfinItem] = []
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var filters: LibraryFilters
    @State private var filterOptions = LibraryFilterOptions.empty
    private let filterStore = LibraryFilterStore()

    init(
        title: String,
        parentID: String? = nil,
        initialFilters: LibraryFilters = .defaults
    ) {
        self.title = title
        self.parentID = parentID
        self.initialFilters = initialFilters
        _filters = State(initialValue: initialFilters)
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                    Text("Couldn't load items")
                        .font(.headline)
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                    Button("Try Again") { Task { await load() } }
                }
            } else if items.isEmpty {
                ContentUnavailableView("No items", systemImage: "tray")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(items) { item in
                            NavigationLink(value: item) {
                                ItemCard(item: item, client: appState.client)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                if filters.isActive {
                    Button("Clear Filters") {
                        applyFilters(.defaults)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("clearFiltersButton")
                    .padding(.bottom)
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                filterMenu
            }
        }
        .task {
            if initialFilters == .defaults {
                filters = filterStore.load(for: filterStorageID)
            }
            async let filterLoad: Void = loadFilterOptions()
            async let itemLoad: Void = load()
            await filterLoad
            await itemLoad
        }
        .navigationDestination(for: JellyfinItem.self) { item in
            if item.isPlayable {
                ItemDetailView(item: item)
            } else {
                ItemListView(title: item.name, parentID: item.id)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if AppState.isFixtureMode {
                items = filteredDemoItems()
            } else {
                items = try await appState.client?.items(
                    parentID: parentID,
                    filters: filters
                ) ?? []
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadFilterOptions() async {
            guard let client = appState.client else { return }
            do {
                if AppState.isFixtureMode {
                    filterOptions = appState.demoFilterOptions()
                } else {
                    filterOptions = try await client.filterOptions(parentID: parentID)
                }
            } catch {
                filterOptions = .empty
            }
        }

        private var filterMenu: some View {
            Menu {
                Menu("Sort") {
                    ForEach(LibrarySort.allCases) { sort in
                        Button {
                            var next = filters
                            next.sort = sort
                            applyFilters(next)
                        } label: {
                            if filters.sort == sort {
                                Label(sort.title, systemImage: "checkmark")
                            } else {
                                Text(sort.title)
                            }
                        }
                    }
                }
                Menu("Watched") {
                    ForEach(WatchFilter.allCases) { watch in
                        Button {
                            var next = filters
                            next.watch = watch
                            applyFilters(next)
                        } label: {
                            if filters.watch == watch {
                                Label(watch.title, systemImage: "checkmark")
                            } else {
                                Text(watch.title)
                            }
                        }
                    }
                }
                Toggle(
                    "Favorites Only",
                    isOn: Binding(
                        get: { filters.favoritesOnly },
                        set: { value in
                            var next = filters
                            next.favoritesOnly = value
                            applyFilters(next)
                        }
                    )
                )
                .accessibilityIdentifier("filter-favorites")
                Toggle(
                    "Collections Only",
                    isOn: Binding(
                        get: { filters.collectionsOnly },
                        set: { value in
                            var next = filters
                            next.collectionsOnly = value
                            applyFilters(next)
                        }
                    )
                )
                .accessibilityIdentifier("filter-collections")
                optionMenu("Genre", values: filterOptions.genres, selected: filters.genre) { value in
                    var next = filters
                    next.genre = value
                    applyFilters(next)
                }
                optionMenu("Studio", values: filterOptions.studios, selected: filters.studio) { value in
                    var next = filters
                    next.studio = value
                    applyFilters(next)
                }
                optionMenu(
                    "Year",
                    values: filterOptions.years.map(String.init),
                    selected: filters.year.map(String.init)
                ) { value in
                    var next = filters
                    next.year = value.flatMap(Int.init)
                    applyFilters(next)
                }
                if filters.isActive {
                    Divider()
                    Button("Clear Filters", role: .destructive) {
                        applyFilters(.defaults)
                    }
                    .accessibilityIdentifier("clearFiltersMenuButton")
                }
            } label: {
                Label(
                    filters.isActive ? "Filters On" : "Sort & Filter",
                    systemImage: "line.3.horizontal.decrease.circle"
                )
            }
            .accessibilityIdentifier("filterMenuButton")
        }

        private func optionMenu(
            _ title: String,
            values: [String],
            selected: String?,
            selection: @escaping (String?) -> Void
        ) -> some View {
            Menu(title) {
                Button("Any") {
                    selection(nil)
                }
                ForEach(values, id: \.self) { value in
                    Button {
                        selection(value)
                    } label: {
                        if selected == value {
                            Label(value, systemImage: "checkmark")
                        } else {
                            Text(value)
                        }
                    }
                }
            }
        }

        private func applyFilters(_ filters: LibraryFilters) {
            self.filters = filters
            filterStore.save(filters, for: filterStorageID)
            Task { await load() }
        }

        private func filteredDemoItems() -> [JellyfinItem] {
            var result = appState.demoLibraryItems().filter(matchesFilters)
            result.sort { lhs, rhs in
                switch filters.sort {
                case .name:
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                case .year, .recent:
                    return (lhs.productionYear ?? 0) > (rhs.productionYear ?? 0)
                case .rating:
                    return (lhs.communityRating ?? 0) > (rhs.communityRating ?? 0)
                }
            }
            return result
        }

        private func matchesFilters(_ item: JellyfinItem) -> Bool {
            (!filters.favoritesOnly || item.userData?.isFavorite == true)
                && matchesWatchFilter(item)
                && (!filters.collectionsOnly || item.type == "BoxSet")
                && (filters.genre.map { item.genres?.contains($0) == true } ?? true)
                && (filters.studio.map { selectedStudio in
                    item.studios?.contains(where: { $0.name == selectedStudio }) == true
                } ?? true)
                && (filters.year.map { item.productionYear == $0 } ?? true)
        }

        private func matchesWatchFilter(_ item: JellyfinItem) -> Bool {
            switch filters.watch {
            case .any:
                return true
            case .watched:
                return item.userData?.played == true
            case .unwatched:
                return item.userData?.played != true
            }
        }

    private var columns: [GridItem] {
#if os(tvOS)
        [GridItem(.adaptive(minimum: 260), spacing: 28)]
#else
        [GridItem(.adaptive(minimum: 140), spacing: 16)]
#endif
    }

    private var filterStorageID: String {
        parentID ?? "all-items"
    }
}

struct ItemCard: View {
    @Environment(\.isFocused) private var isFocused
    let item: JellyfinItem
    let client: JellyfinClient?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            poster
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 5) {
                        if item.userData?.isFavorite == true {
                            Image(systemName: "heart.fill")
                        }
                        if item.userData?.played == true {
                            Image(systemName: "checkmark.circle.fill")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(8)
                }
            Text(item.name)
                .font(.headline)
                .lineLimit(2)
            HStack {
                if let productionYear = item.productionYear {
                    Text(String(productionYear))
                }
                if let duration = item.duration {
                    Text(duration)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .scaleEffect(tvFocusScale)
        .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: isFocused ? 20 : 0)
        .animation(.easeOut(duration: 0.2), value: isFocused)
    }

    @ViewBuilder
    private var poster: some View {
        AsyncImage(url: client?.imageURL(for: item)) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit()
            case .empty:
                ZStack {
                    Color.gray.opacity(0.15)
                    ProgressView()
                }
            case .failure:
                placeholder
            @unknown default:
                placeholder
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
    }

    private var placeholder: some View {
        ZStack {
            Color.purple.opacity(0.15)
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(.purple)
        }
    }

    private var tvFocusScale: CGFloat {
#if os(tvOS)
        isFocused ? 1.05 : 1
#else
        1
#endif
    }
}
