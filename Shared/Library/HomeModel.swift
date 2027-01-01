import CinewispCore
import Foundation
import Observation

/// What's new in one library.
struct RecentlyAdded: Identifiable {
    let library: JellyfinItem
    let items: [JellyfinItem]

    var id: String { library.id }
    var title: String { "Recently Added in \(library.name)" }
}

/// The rows on Home, and the libraries that Browse shows too.
@MainActor
@Observable
final class HomeModel {
    private(set) var libraries: [JellyfinItem] = []
    /// True once libraries have loaded successfully, so an empty list means "nothing here" rather than "still loading".
    private(set) var hasLoadedLibraries = false
    /// Why libraries couldn't load. Kept separate from other rows so their results can't hide it.
    private(set) var librariesErrorMessage: String?
    /// A non-blocking note shown when some rows (like Continue Watching) couldn't load.
    private(set) var noticeMessage: String?
    var noticeTitle: String { showsSavedHome ? "This is what was here last time" : "Some rows couldn't load" }
    private(set) var resumeItems: [JellyfinItem] = []
    private(set) var nextUpItems: [JellyfinItem] = []
    private(set) var recentlyAdded: [RecentlyAdded] = []
    private(set) var recommendedItems: [JellyfinItem] = []
    private(set) var featuredCollections: [JellyfinItem] = []
    /// Shortcuts that Browse shows, which works the same without them.
    private(set) var genres: [String] = []
    private(set) var isLoading = false
    /// Loads Home for whoever became the current profile.
    private(set) var profileLoad: Task<Void, Never>?

    private let account: AccountModel
    private let playlists: PlaylistsModel
    private let pictures: PicturePreparer
    private var loadGeneration = RequestGeneration()
    /// `nil` where nothing may stay behind, as in Demo Mode and tests.
    private let store: HomeStore?
    /// Whether everything here is from the last time, and the library wasn't asked yet.
    private(set) var showsSavedHome = false
    private let topShelfStore: TopShelfStore
    /// Made-up titles have no place among someone's real ones.
    private let offersToSystemSearch: Bool

    /// New movies and shows from every library.
    var latestItems: [JellyfinItem] {
        recentlyAdded.flatMap(\.items).filter { ["Movie", "Series", "Episode", "Video"].contains($0.type) }
    }

    /// Something to show for a library, whose own picture often has its name in it a second time.
    func newestItem(in library: JellyfinItem) -> JellyfinItem? {
        if library.isCollectionsLibrary { return featuredCollections.first }
        return recentlyAdded.first { $0.id == library.id }?.items.first
    }

    /// Every video on Home, each one once.
    var titles: [JellyfinItem] {
        var known: Set<String> = []
        return (resumeItems + nextUpItems + latestItems + recommendedItems).filter {
            $0.type != "Audio" && known.insert($0.id).inserted
        }
    }

    init(
        account: AccountModel,
        playlists: PlaylistsModel,
        pictures: PicturePreparer,
        topShelfStore: TopShelfStore = TopShelfStore(),
        store: HomeStore? = nil,
        offersToSystemSearch: Bool = true
    ) {
        self.account = account
        self.playlists = playlists
        self.pictures = pictures
        self.topShelfStore = topShelfStore
        self.store = store
        self.offersToSystemSearch = offersToSystemSearch
    }

    func load() async {
        let generation = loadGeneration.begin()
        isLoading = true
        defer {
            if loadGeneration.isCurrent(generation) {
                isLoading = false
            }
        }
        await account.locateServer()
        await loadRows(generation)
        // The server may have a new address on this network.
        if librariesErrorMessage != nil, loadGeneration.isCurrent(generation),
           await account.locateServer(searchesNearby: true) {
            await loadRows(generation)
        }
        await loadRecommendations(generation)
        save(generation)
        if loadGeneration.isCurrent(generation), offersToSystemSearch {
            SystemSearch.offer(titles)
        }
        await updateTopShelf(generation)
        if loadGeneration.isCurrent(generation) {
            preparePictures()
        }
    }

    /// Someone else is watching, or nobody is.
    func loadForNewProfile() {
        showSavedHome()
        profileLoad = account.session == nil ? nil : Task { await load() }
    }

    /// Fills Home with what it showed last, until the library answers.
    func showSavedHome() {
        guard libraries.isEmpty, let profileID, let saved = store?.home(forProfile: profileID) else { return }
        showsSavedHome = true
        libraries = saved.libraries
        resumeItems = saved.resumeItems
        nextUpItems = saved.nextUpItems
        recentlyAdded = saved.recentlyAdded.map { RecentlyAdded(library: $0.library, items: $0.items) }
        recommendedItems = saved.recommendedItems
        featuredCollections = saved.featuredCollections
    }

    /// Only what the library just confirmed is worth keeping.
    private func save(_ generation: UInt64) {
        guard loadGeneration.isCurrent(generation), hasLoadedLibraries, librariesErrorMessage == nil, let profileID else { return }
        store?.save(SavedHome(
            libraries: libraries,
            resumeItems: resumeItems,
            nextUpItems: nextUpItems,
            recentlyAdded: recentlyAdded.map { SavedHome.Row(library: $0.library, items: $0.items) },
            recommendedItems: recommendedItems,
            featuredCollections: featuredCollections
        ), forProfile: profileID)
    }

    private var profileID: String? { account.session.map { SavedProfile.identifier(for: $0) } }

    /// Everything someone can reach from Home, starting with what's closest.
    private func preparePictures() {
        pictures.prepare(recentlyAdded.flatMap(\.items) + recommendedItems, as: .recent)
        pictures.prepare(resumeItems + nextUpItems, as: .wide)
        pictures.prepareLibraryCards(showing: libraries.compactMap(newestItem))
        pictures.preparePages(of: titles)
        pictures.prepareLibraries(libraries.filter { $0.collectionType != "music" })
    }

    /// Loads whatever is missing. It finishes even when the screen that asked is gone, because other screens wait for it.
    func loadIfNeeded() async {
        guard !isLoading, showsSavedHome || libraries.isEmpty || resumeItems.isEmpty || nextUpItems.isEmpty || recentlyAdded.isEmpty else { return }
        await Task { await load() }.value
    }

    private func loadRows(_ generation: UInt64) async {
        guard loadGeneration.isCurrent(generation) else { return }
        noticeMessage = nil
        async let libraries: Void = loadLibrariesAndLatestItems(generation)
        async let resume: Void = loadResumeItems(generation)
        async let nextUp: Void = loadNextUpItems(generation)
        async let collections: Void = loadFeaturedCollections(generation)
        async let playlists: Void = loadPlaylists(generation)
        await libraries
        await resume
        await nextUp
        await collections
        await playlists
    }

    func loadLibraries() async {
        await loadLibraries(loadGeneration.current)
    }

    func loadGenres() async {
        if let found = try? await account.ask({ try await $0.genres() }) {
            genres = found
        } else if genres.isEmpty {
            genres = await account.recall { try await $0.genres() } ?? []
        }
    }

    func loadPlaylists() async {
        await loadPlaylists(loadGeneration.current)
    }

    /// Updates the rows that change after watching something.
    func loadProgress() async {
        // Starting something shorter would end a full load, and leave its rows empty.
        guard !isLoading, !showsSavedHome else {
            await load()
            return
        }
        let generation = loadGeneration.begin()
        await loadResumeItems(generation)
        await loadNextUpItems(generation)
        save(generation)
        await updateTopShelf(generation)
    }

    /// Shows something that was just marked, without waiting for the server's lists.
    func apply(_ change: ItemChange) {
        resumeItems = resumeItems.applying(change).filter { $0.id != change.itemID || $0.hasProgress }
        nextUpItems = nextUpItems.applying(change)
        recentlyAdded = recentlyAdded.map { RecentlyAdded(library: $0.library, items: $0.items.applying(change)) }
        recommendedItems = recommendedItems.applying(change)
        featuredCollections = featuredCollections.applying(change)
    }

    /// Forgets everything shown, including anything still loading.
    func clear() {
        _ = loadGeneration.begin()
        isLoading = false
        showsSavedHome = false
        libraries = []
        hasLoadedLibraries = false
        librariesErrorMessage = nil
        noticeMessage = nil
        resumeItems = []
        nextUpItems = []
        recentlyAdded = []
        recommendedItems = []
        featuredCollections = []
        genres = []
        if offersToSystemSearch {
            SystemSearch.offer([])
        }
        topShelfStore.clear()
    }

    private func loadLibrariesAndLatestItems(_ generation: UInt64) async {
        await loadLibraries(generation)
        await loadLatestItems(generation)
    }

    private func loadLibraries(_ generation: UInt64) async {
        guard let client = account.client else { return }
        do {
            let result = try await client.libraries()
            guard loadGeneration.isCurrent(generation) else { return }
            libraries = result
            showsSavedHome = false
            librariesErrorMessage = nil
            hasLoadedLibraries = true
        } catch {
            guard loadGeneration.isCurrent(generation),
                  let message = account.handleFailure(error) else { return }
            librariesErrorMessage = message
        }
    }

    private func loadResumeItems(_ generation: UInt64) async {
        if let items = await fetch(generation, from: { try await $0.resumeItems() }) {
            resumeItems = items
        }
    }

    private func loadNextUpItems(_ generation: UInt64) async {
        if let items = await fetch(generation, from: { try await $0.nextUpItems() }) {
            nextUpItems = items
        }
    }

    private func loadLatestItems(_ generation: UInt64) async {
        let sources = libraries.filter(\.hasNewTitles)
        let loads = sources.map { library in
            Task {
                await fetch(generation) { try await $0.latestItems(in: library.id) }
            }
        }
        var loaded: [String: [JellyfinItem]] = [:]
        for (library, load) in zip(sources, loads) {
            loaded[library.id] = await load.value
        }
        guard loadGeneration.isCurrent(generation) else { return }
        let previous = Dictionary(uniqueKeysWithValues: recentlyAdded.map { ($0.id, $0.items) })
        recentlyAdded = sources.compactMap { library in
            // A row that couldn't refresh keeps what it already shows.
            let items = loaded[library.id] ?? previous[library.id] ?? []
            return items.isEmpty ? nil : RecentlyAdded(library: library, items: items)
        }
    }

    private func loadFeaturedCollections(_ generation: UInt64) async {
        if let items = await fetch(generation, from: { try await $0.featuredCollections() }) {
            featuredCollections = items
        }
    }

    private func loadPlaylists(_ generation: UInt64) async {
        do {
            try await playlists.load()
        } catch {
            recordFailure(error, generation)
        }
    }

    private func loadRecommendations(_ generation: UInt64) async {
        guard loadGeneration.isCurrent(generation) else { return }
        guard let seed = resumeItems.first ?? nextUpItems.first else {
            recommendedItems = []
            return
        }
        let items = await fetch(generation) { try await $0.similarItems(to: seed.id) }
        guard loadGeneration.isCurrent(generation) else { return }
        recommendedItems = (items ?? []).filter { $0.id != seed.id }
    }

    /// Returns `nil` when the items couldn't load or are no longer wanted.
    private func fetch(
        _ generation: UInt64,
        from server: @MainActor (JellyfinClient) async throws -> [JellyfinItem]
    ) async -> [JellyfinItem]? {
        guard let client = account.client else { return nil }
        do {
            let items = try await server(client)
            return loadGeneration.isCurrent(generation) ? items : nil
        } catch {
            recordFailure(error, generation)
            return nil
        }
    }

    private func recordFailure(_ error: Error, _ generation: UInt64) {
        guard loadGeneration.isCurrent(generation),
              let message = account.handleFailure(error) else { return }
        noticeMessage = noticeMessage ?? message
    }

#if os(tvOS)
    private static let sharedCount = 8
    private static let sharedPictureWidth = 1_920
#else
    // The widget is small, and keeps little in memory.
    private static let sharedCount = 2
    private static let sharedPictureWidth = 800
#endif

    /// Shares what to watch with the top of the Apple TV Home Screen, and with the widget on iPhone and iPad.
    private func updateTopShelf(_ generation: UInt64) async {
#if !os(macOS)
        guard let session = account.session else {
            guard loadGeneration.isCurrent(generation) else { return }
            topShelfStore.clear()
            return
        }
        guard loadGeneration.isCurrent(generation) else { return }
        let profileID = SavedProfile.identifier(for: session)
        // Without anything to continue, new videos are more useful than a fixed picture.
        let newVideos = resumeItems.isEmpty && nextUpItems.isEmpty
            ? latestItems.filter { $0.isPlayable && $0.type != "Audio" }.prefix(Self.sharedCount)
            : []
        let snapshot = TopShelfSnapshot(
            profileID: profileID,
            continueWatching: await topShelfEntries(from: resumeItems.prefix(Self.sharedCount)),
            nextUp: await topShelfEntries(from: nextUpItems.prefix(Self.sharedCount)),
            recentlyAdded: await topShelfEntries(from: newVideos)
        )
        guard loadGeneration.isCurrent(generation) else { return }
        topShelfStore.save(snapshot)
#endif
    }

    private func topShelfEntries<T: Collection>(
        from items: T
    ) async -> [TopShelfEntry] where T.Element == JellyfinItem {
        var entries: [TopShelfEntry] = []
        for item in items {
            var imageFileName: String?
            if let client = account.client,
               let data = try? await client.artworkData(for: item, type: "Backdrop", maxWidth: Self.sharedPictureWidth) {
                imageFileName = topShelfStore.cacheImage(data, for: item.id)
            }
            entries.append(TopShelfEntry(
                id: item.id,
                title: item.name,
                subtitle: item.episodeLabel ?? item.remainingDuration,
                imageFileName: imageFileName,
                progress: item.hasProgress ? item.userData?.playedPercentage.map { min(max($0 / 100, 0), 1) } : nil
            ))
        }
        return entries
    }
}
