import CinewispCore
import SwiftUI

struct AuthenticatedArtworkImage: View {
    let client: JellyfinClient?
    let item: JellyfinItem
    let type: String
    let maxWidth: Int
    let contentMode: ArtworkContentMode

    @State private var image: PlatformImage?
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
                Image(platformImage: image)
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
                    image = if let data { await PlatformImage.prepared(from: data) } else { nil }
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
