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
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode.fills(with: image.size) ? .fill : .fit)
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
                if let samples = AppState.samples {
                    image = samples.picture(for: item, type: type)
                } else {
                    let data = try await client?.artworkData(for: item, type: type, maxWidth: maxWidth)
                    // Reading a picture takes long enough to interrupt scrolling.
                    image = await data.flatMap(UIImage.init(data:))?.byPreparingForDisplay()
                }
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
    /// Shows the whole picture in a space of this shape, unless it's so close that only thin bars would be left.
    case fit(CGFloat)

    func fills(with size: CGSize) -> Bool {
        guard case .fit(let shape) = self, size.height > 0 else { return true }
        return abs(size.width / size.height / shape - 1) < 0.15
    }
}

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var path = NavigationPath()
#if os(tvOS)
    @FocusState private var focusedCardID: String?
    @State private var lastHighlightedItem: JellyfinItem?
    /// Whether the large title is on the screen, which should match the picture behind it.
    @State private var showsHeroTitle = true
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
                            if let hero {
                                heroView(hero)
                            }
                            if let notice = appState.home.noticeMessage {
                                HomeNoticeView(message: notice) {
                                    Task { await appState.home.load() }
                                }
                                .padding(.horizontal, Style.margin)
                            }
                            if let days = appState.purchases.access.daysToMention, appState.purchases.isOffered {
                                Button {
                                    appState.showOffer()
                                } label: {
                                    Label(TrialText.remaining(days), systemImage: "clock")
                                        .font(.subheadline)
                                        .frame(minHeight: Style.buttonHeight)
                                }
                                .quietButton()
                                .padding(.horizontal, Style.margin)
                                .accessibilityIdentifier("trial-reminder")
                            }
                            if !remainingResumeItems.isEmpty {
                                CardRow(title: "Continue Watching", items: remainingResumeItems, shape: .wide) {
                                    ForEach(remainingResumeItems) { item in
                                        playCard(
                                            item,
                                            identifier: "continue-watching-\(item.id)",
                                            isInContinueWatching: true
                                        )
                                    }
                                }
                            }
                            if !remainingNextUpItems.isEmpty {
                                CardRow(title: "Next Up", items: remainingNextUpItems, shape: .wide) {
                                    ForEach(remainingNextUpItems) { item in
                                        playCard(item, identifier: "next-up-\(item.id)")
                                    }
                                }
                            }
                            librariesRow
                            ForEach(appState.home.recentlyAdded) { row in
                                recentlyAddedRow(row)
                            }
                            if !appState.home.recommendedItems.isEmpty {
                                CardRow(title: "Recommended for You", items: appState.home.recommendedItems, shape: .recent) {
                                    ForEach(appState.home.recommendedItems) { item in
                                        pageCard(item, identifier: "recommended-\(item.id)")
                                    }
                                }
                            }
                            if hasNoRows, appState.home.noticeMessage == nil {
                                MessageView(
                                    "Find something to watch",
                                    systemImage: "square.grid.2x2",
                                    message: "Choose Browse to see everything in your library."
                                )
                            }
                        }
                        .padding(.vertical, hero == nil ? Style.panelPadding : 0)
                        .padding(.bottom)
                    }
#if os(iOS)
                    // The picture reaches the top of the screen, behind the time and the Profile button.
                    .ignoresSafeArea(edges: hero == nil ? [] : .top)
                    .fadesBehindTopBar()
#endif
                }
            }
            .mainTitle("Home", hasTopPicture: hero != nil)
#if os(tvOS)
            .overScene {
                // A message about a problem needs a calm background.
                if !appState.home.libraries.isEmpty {
                    SceneBackground(
                        item: highlightedItem,
                        client: appState.client,
                        isDimmed: focusedCardID != nil && focusedCardID != hero?.identifier && focusedCardID != "hero-details"
                    )
                }
            }
            .onChange(of: focusedCardID) { _, identifier in
                if let item = identifier.flatMap(item(identifier:)) {
                    lastHighlightedItem = item
                }
            }
            .defaultFocus($focusedCardID, hero?.identifier)
#endif
            .cinewispNavigationDestination()
            .refreshable {
                await appState.home.load()
            }
        }
        .onChange(of: appState.titleToShow, initial: true) { _, title in
            guard let title else { return }
            path = NavigationPath([title])
            appState.titleToShow = nil
        }
        .task {
            await appState.home.loadIfNeeded()
        }
    }

    private struct Hero {
        let item: JellyfinItem
        let identifier: String
    }

    /// What someone was watching last, or else what comes next. Very large text doesn't fit over a picture.
    private var hero: Hero? {
        guard !dynamicTypeSize.isAccessibilitySize else { return nil }
        if let item = appState.home.resumeItems.first {
            return Hero(item: item, identifier: "continue-watching-\(item.id)")
        }
        return appState.home.nextUpItems.first.map {
            Hero(item: $0, identifier: "next-up-\($0.id)")
        }
    }

    private var remainingResumeItems: [JellyfinItem] {
        appState.home.resumeItems.filter { $0.id != hero?.item.id }
    }

    private var remainingNextUpItems: [JellyfinItem] {
        appState.home.nextUpItems.filter { $0.id != hero?.item.id }
    }

    private func heroView(_ hero: Hero) -> some View {
#if os(tvOS)
        HomeHeroView(item: hero.item, identifier: hero.identifier, showDetails: {
            path.append(hero.item)
        }, focus: $focusedCardID)
        .onGeometryChange(for: Bool.self) {
            $0.frame(in: .global).minY > -(Style.heroTopSpace + Style.titleLogoHeight)
        } action: { showsHeroTitle = $0 }
#else
        HomeHeroView(item: hero.item, identifier: hero.identifier) {
            path.append(hero.item)
        }
#endif
    }

#if os(tvOS)
    private var highlightedItem: JellyfinItem? {
        if showsHeroTitle, let hero { return hero.item }
        return lastHighlightedItem ?? hero?.item ?? appState.home.latestItems.first
    }

    /// The title behind a highlighted card. Libraries keep the picture that's already there.
    private func item(identifier: String) -> JellyfinItem? {
        let home = appState.home
        if identifier == "hero-details" { return hero?.item }
        let rows = [
            ("continue-watching-", home.resumeItems), ("next-up-", home.nextUpItems),
            ("recently-added-", home.latestItems), ("recommended-", home.recommendedItems)
        ]
        for (prefix, items) in rows where identifier.hasPrefix(prefix) {
            return items.first { prefix + $0.id == identifier }
        }
        return nil
    }
#endif

    private var librariesRow: some View {
        CardRow(title: "Libraries") {
            ForEach(appState.home.libraries) { library in
                NavigationLink(value: library) {
                    LibraryCard(library: library)
                }
                .cardButton()
                .accessibilityIdentifier("home-library-\(library.id)")
#if os(tvOS)
                .focused($focusedCardID, equals: "home-library-\(library.id)")
#endif
            }
        }
    }

    private func recentlyAddedRow(_ row: RecentlyAdded) -> some View {
        CardRow(items: row.items, shape: .recent) {
            SectionLink(title: row.title, value: CinewispPage.recentlyAdded(title: row.title, libraryID: row.library.id))
                .accessibilityIdentifier("see-all-recent-\(row.id)")
#if os(tvOS)
                .focused($focusedCardID, equals: "see-all-recent-\(row.id)")
#endif
        } cards: {
            ForEach(row.items) { item in
                pageCard(item, identifier: "recently-added-\(item.id)")
            }
        }
    }

    /// A poster opens its page here like everywhere else. Only the wide pictures with a play symbol start right away.
    private func pageCard(_ item: JellyfinItem, identifier: String) -> some View {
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

    private func playCard(
        _ item: JellyfinItem,
        identifier: String,
        isInContinueWatching: Bool = false
    ) -> some View {
        Button {
            appState.play(item)
        } label: {
            MediaCard(item: item, client: appState.client, shape: .wide, showsProgress: isInContinueWatching)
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
    let title: String
    let parentID: String?
    let initialFilters: LibraryFilters
    let isSeason: Bool
    @State private var pager = ItemPager(startsLoading: true)
    @State private var filters: LibraryFilters
    @State private var filterOptions = LibraryFilterOptions.empty
    private let filterStore = LibraryFilterStore()

    init(
        title: String,
        parentID: String? = nil,
        initialFilters: LibraryFilters = .defaults,
        isSeason: Bool = false
    ) {
        self.isSeason = isSeason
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
                MessageView(
                    hasChosenFilters ? "No matches" : "Nothing here yet",
                    systemImage: "tray",
                    message: hasChosenFilters ? "Nothing here matches your filters." : nil
                ) {
                    if hasChosenFilters {
                        Button {
                            applyFilters(initialFilters)
                        } label: {
                            Text("Clear Filters").actionLabel()
                        }
                        .prominentButton()
                        .accessibilityIdentifier("clearFiltersButton")
                    }
                }
            } else {
                // One view only: the toolbar and loading below would otherwise be added once for each.
                ScrollView {
                    CardColumns(width: isSeason ? Style.wideCardWidth : Style.posterWidth) {
                        ForEach(pager.items) { item in
                            NavigationLink(value: item) {
                                MediaCard(
                                    item: item,
                                    client: appState.client,
                                    shape: isSeason ? .episode : .poster,
                                    showsProgress: isSeason && item.hasProgress,
                                    fillsWidth: true
                                )
                            }
                            .cardButton()
                            .itemMenu(item)
                            .loadsMore(from: pager, after: item, appState: appState)
                        }
                    }
                    .padding(.horizontal, Style.margin)
                    .padding(.top, Style.topSpacing)
                    .padding(.bottom)
                    PageFooter(pager: pager)
                }
            }
        }
        // A season is short and already in order, so it needs no filters.
        .screenTitle(title, showsButton: showsButton) {
            if isSeason {
                seasonDownloadButton
            } else {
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
    }

#if os(iOS)
    private var showsButton: Bool { !isSeason || !remainingDownloads.isEmpty }

    private var remainingDownloads: [JellyfinItem] {
        pager.items.filter { $0.isDownloadable && appState.downloads.record(for: $0.id) == nil }
    }

    private var seasonDownloadButton: some View {
        Button {
            Task {
                await pager.loadAll(appState: appState)
                await appState.downloads.add(remainingDownloads)
            }
        } label: {
            Label("Download Season", systemImage: "arrow.down.circle")
        }
        .accessibilityIdentifier("download-season")
    }
#else
    private var showsButton: Bool { !isSeason }
    private var seasonDownloadButton: some View { EmptyView() }
#endif

    private func load(reset: Bool = false) async {
        let filters = filters
        let cards = isSeason ? MediaCard.Shape.episode : .poster
        await pager.load(appState: appState, reset: reset, cards: cards) { startIndex, limit in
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
                Menu {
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
                } label: {
                    choiceLabel("Sort", choice: filters.sort.title)
                }
                Menu {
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
                } label: {
                    choiceLabel("Watched", choice: filters.watch.title)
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
                if hasChosenFilters {
                    Divider()
                    Button("Clear Filters") {
                        applyFilters(initialFilters)
                    }
                    .accessibilityIdentifier("clearFiltersMenuButton")
                }
            } label: {
#if os(tvOS)
                // An icon would be hard to recognize from the sofa.
                Text(filterMenuTitle)
#else
                Label(
                    filterMenuTitle,
                    systemImage: hasChosenFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
                )
#endif
            }
            .accessibilityLabel(filterMenuTitle)
            .accessibilityIdentifier("filterMenuButton")
        }

        private func optionMenu(
            _ title: String,
            values: [String],
            selected: String?,
            selection: @escaping (String?) -> Void
        ) -> some View {
            Menu {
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
            } label: {
                choiceLabel(title, choice: selected ?? "Any")
            }
        }

        /// Shows what's chosen without opening the menu.
        @ViewBuilder
        private func choiceLabel(_ title: String, choice: String) -> some View {
            Text(title)
            Text(choice)
        }

        private func applyFilters(_ filters: LibraryFilters) {
            self.filters = filters
            if initialFilters == .defaults {
                filterStore.save(filters, for: filterStorageID)
            }
            Task { await load(reset: true) }
        }

    /// A genre's own page is already limited to that genre, which isn't something to clear.
    private var hasChosenFilters: Bool { filters != initialFilters }

    private var filterMenuTitle: String { hasChosenFilters ? "Filters On" : "Sort & Filter" }

    private var filterStorageID: String {
        parentID ?? "all-items"
    }
}
