import SwiftUI
import UIKit

struct AuthenticatedArtworkImage: View {
    let client: JellyfinClient?
    let item: JellyfinItem
    let type: String
    let maxWidth: Int
    let contentMode: ArtworkContentMode

    @State private var image: UIImage?
    @State private var isUnavailable = false
    @State private var loadedArtworkID: String?

    init(
        client: JellyfinClient?,
        item: JellyfinItem,
        type: String = "Primary",
        maxWidth: Int = 600,
        contentMode: ArtworkContentMode = .fill
    ) {
        self.client = client
        self.item = item
        self.type = type
        self.maxWidth = maxWidth
        self.contentMode = contentMode
    }

    var body: some View {
        Group {
            if let image {
                switch contentMode {
                case .fill:
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                case .fit:
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
            } else if isUnavailable {
                Image(systemName: item.placeholderSymbol)
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            } else {
                ProgressView()
            }
        }
        .task(id: artworkID) {
            // Coming back to a screen keeps the picture that's already there.
            guard loadedArtworkID != artworkID else { return }
            image = nil
            isUnavailable = false
            do {
                let data = try await client?.artworkData(for: item, type: type, maxWidth: maxWidth)
                image = data.flatMap(UIImage.init(data:))
                isUnavailable = image == nil
                loadedArtworkID = image == nil ? nil : artworkID
            } catch {
                // Leaving the screen isn't a missing picture; it loads again on return.
                isUnavailable = !UserFacingError.isCancellation(error)
            }
        }
    }
}

private extension AuthenticatedArtworkImage {
    var artworkID: String { "\(item.artworkSource.id)-\(type)-\(maxWidth)" }
}

enum ArtworkContentMode {
    case fill
    case fit
}

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var path = NavigationPath()
#if os(tvOS)
    @FocusState private var focusedCardID: String?
#endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if appState.home.libraries.isEmpty, let error = appState.home.librariesErrorMessage {
                    PrimaryErrorView(
                        title: "Couldn't load your library",
                        message: error
                    ) {
                        Task { await appState.home.load() }
                    }
                } else if appState.home.libraries.isEmpty, appState.home.hasLoadedLibraries {
                    EmptyLibraryView {
                        Task { await appState.home.load() }
                    }
                } else if appState.home.libraries.isEmpty {
                    LoadingStateView("Loading your library…")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                            if let notice = appState.home.noticeMessage {
                                HomeNoticeView(message: notice) {
                                    Task { await appState.home.load() }
                                }
                                .padding(.horizontal)
                            }
#if os(iOS)
                            librariesRow
#endif
                            if !appState.home.resumeItems.isEmpty {
                                CardRow(title: "Continue Watching") {
                                    ForEach(appState.home.resumeItems) { item in
                                        playCard(
                                            item,
                                            identifier: "continue-watching-\(item.id)",
                                            isInContinueWatching: true
                                        )
                                    }
                                }
                            }
                            if !appState.home.nextUpItems.isEmpty {
                                CardRow(title: "Next Up") {
                                    ForEach(appState.home.nextUpItems) { item in
                                        playCard(item, identifier: "next-up-\(item.id)")
                                    }
                                }
                            }
#if os(tvOS)
                            // Continuing comes first with a remote, where every row above it is another press.
                            librariesRow
#endif
                            ForEach(appState.home.recentlyAdded) { row in
                                recentlyAddedRow(row)
                            }
                            if !appState.home.recommendedItems.isEmpty {
                                CardRow(title: "Recommended for You") {
                                    ForEach(appState.home.recommendedItems) { item in
                                        playCard(item, identifier: "recommended-\(item.id)")
                                    }
                                }
                            }
                            if hasNoRows, appState.home.noticeMessage == nil {
                                ContentUnavailableView(
                                    "Find something to watch",
                                    systemImage: "square.grid.2x2",
                                    description: Text("Choose Browse to see everything in your library.")
                                )
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .mainTitle("Home")
            .cinewispNavigationDestination()
#if os(tvOS)
            .defaultFocus($focusedCardID, appState.home.resumeItems.first.map { "continue-watching-\($0.id)" })
#endif
            .refreshable {
                await appState.home.load()
            }
        }
        .task {
            if appState.home.libraries.isEmpty ||
                appState.home.resumeItems.isEmpty ||
                appState.home.nextUpItems.isEmpty ||
                appState.home.recentlyAdded.isEmpty {
                await appState.home.load()
            }
        }
    }

    private var librariesRow: some View {
        CardRow(title: "Libraries") {
            ForEach(appState.home.libraries) { library in
                NavigationLink(value: library) {
                    MediaCard(item: library, client: appState.client, shape: .library)
                }
                .cardButton()
                .accessibilityIdentifier("home-library-\(library.id)")
            }
        }
    }

    private func recentlyAddedRow(_ row: RecentlyAdded) -> some View {
        CardRow {
            SectionLink(title: row.title) {
                ItemListView(
                    title: row.title,
                    parentID: row.library.id,
                    initialFilters: LibraryFilters(sort: .recent)
                )
            }
            .accessibilityIdentifier("see-all-recent-\(row.id)")
        } cards: {
            ForEach(row.items) { item in
                let identifier = "recently-added-\(item.id)"
                if item.isPlayable {
                    playCard(item, identifier: identifier, shape: .recent)
                } else {
                    NavigationLink(value: item) {
                        MediaCard(item: item, client: appState.client, shape: .recent)
                    }
                    .cardButton()
                    .itemMenu(item)
                    .accessibilityIdentifier(identifier)
#if os(tvOS)
                    .focused($focusedCardID, equals: identifier)
#endif
                }
            }
        }
    }

    private func playCard(
        _ item: JellyfinItem,
        identifier: String,
        shape: MediaCard.Shape = .wide,
        isInContinueWatching: Bool = false
    ) -> some View {
        Button {
            appState.play(item)
        } label: {
            MediaCard(item: item, client: appState.client, shape: shape, showsProgress: isInContinueWatching)
        }
        .cardButton()
        .itemMenu(item, isInContinueWatching: isInContinueWatching) {
            path.append(item)
        }
        .accessibilityIdentifier(identifier)
#if os(tvOS)
        .focused($focusedCardID, equals: identifier)
#endif
    }

    private var hasNoRows: Bool {
        appState.home.resumeItems.isEmpty && appState.home.nextUpItems.isEmpty
            && appState.home.recentlyAdded.isEmpty && appState.home.recommendedItems.isEmpty
    }
}

struct ItemListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let parentID: String?
    let initialFilters: LibraryFilters
    @State private var pager = ItemPager(startsLoading: true)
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
            if pager.isLoading {
                LoadingStateView("Loading items…")
            } else if let errorMessage = pager.errorMessage {
                PrimaryErrorView(
                    title: "Couldn't load these items",
                    message: errorMessage
                ) {
                    Task { await load() }
                }
            } else if pager.items.isEmpty {
                ContentUnavailableView("No items", systemImage: "tray")
            } else {
                ScrollView {
                    LazyVGrid(columns: Style.posterGrid(isLargeText: dynamicTypeSize.isAccessibilitySize), spacing: Style.sectionSpacing) {
                        ForEach(pager.items) { item in
                            NavigationLink(value: item) {
                                MediaCard(item: item, client: appState.client, fillsWidth: true)
                            }
                            .cardButton()
                            .itemMenu(item)
                            .loadsMore(from: pager, after: item, appState: appState)
                        }
                    }
                    .padding()
                    PageFooter(pager: pager)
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
        .screenTitle(title)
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
        .updates(pager, from: appState.actions)
        .cinewispNavigationDestination()
    }

    private func load(reset: Bool = false) async {
        let filters = filters
        await pager.load(appState: appState, reset: reset) { startIndex, limit in
            if let samples = AppState.samples {
                return samples.itemPage(parentID: parentID, filters: filters, startIndex: startIndex, limit: limit)
            }
            guard let client = appState.client else { throw CancellationError() }
            return try await client.itemPage(
                parentID: parentID,
                filters: filters,
                startIndex: startIndex,
                limit: limit
            )
        }
    }

    private func loadFilterOptions() async {
            guard let client = appState.client else { return }
            do {
                if let samples = AppState.samples {
                    filterOptions = samples.filterOptions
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
                    Button("Clear Filters") {
                        applyFilters(.defaults)
                    }
                    .accessibilityIdentifier("clearFiltersMenuButton")
                }
            } label: {
                let title = filters.isActive ? "Filters On" : "Sort & Filter"
#if os(tvOS)
                // The toolbar shows only the icon of a label, too small to recognize from the sofa.
                Text(title)
#else
                Label(title, systemImage: "line.3.horizontal.decrease")
#endif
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
            Task { await load(reset: true) }
        }

    private var filterStorageID: String {
        parentID ?? "all-items"
    }
}
