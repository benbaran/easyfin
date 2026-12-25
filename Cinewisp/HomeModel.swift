import Foundation
import Observation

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
    private(set) var resumeItems: [JellyfinItem] = []
    private(set) var nextUpItems: [JellyfinItem] = []
    private(set) var latestItems: [JellyfinItem] = []
    private(set) var recommendedItems: [JellyfinItem] = []
    private(set) var featuredCollections: [JellyfinItem] = []

    private let account: AccountModel
    private let playlists: PlaylistsModel
    private var loadGeneration = RequestGeneration()
#if os(tvOS)
    private let topShelfStore = TopShelfStore()
#endif

    init(account: AccountModel, playlists: PlaylistsModel) {
        self.account = account
        self.playlists = playlists
    }

    func load() async {
        let generation = loadGeneration.begin()
        noticeMessage = nil
        async let libraries: Void = loadLibraries(generation)
        async let resume: Void = loadResumeItems(generation)
        async let nextUp: Void = loadNextUpItems(generation)
        async let latest: Void = loadLatestItems(generation)
        async let collections: Void = loadFeaturedCollections(generation)
        async let playlists: Void = loadPlaylists(generation)
        await libraries
        await resume
        await nextUp
        await latest
        await collections
        await playlists
        await loadRecommendations(generation)
#if os(tvOS)
        await updateTopShelf(generation)
#endif
    }

    func loadLibraries() async {
        await loadLibraries(loadGeneration.current)
    }

    func loadPlaylists() async {
        await loadPlaylists(loadGeneration.current)
    }

    /// Updates the rows that change after watching something.
    func loadProgress() async {
        let generation = loadGeneration.begin()
        await loadResumeItems(generation)
        await loadNextUpItems(generation)
    }

    /// Forgets everything shown, including anything still loading.
    func clear() {
        _ = loadGeneration.begin()
        libraries = []
        hasLoadedLibraries = false
        librariesErrorMessage = nil
        noticeMessage = nil
        resumeItems = []
        nextUpItems = []
        latestItems = []
        recommendedItems = []
        featuredCollections = []
#if os(tvOS)
        if account.session == nil {
            topShelfStore.clear()
        }
#endif
    }

    private func loadLibraries(_ generation: UInt64) async {
        guard let client = account.client else { return }
        do {
            let result = if let samples = AppState.samples {
                try samples.libraries()
            } else {
                try await client.libraries()
            }
            guard loadGeneration.isCurrent(generation) else { return }
            libraries = result
            librariesErrorMessage = nil
            hasLoadedLibraries = true
        } catch {
            guard loadGeneration.isCurrent(generation),
                  let message = account.presentableMessage(for: error) else { return }
            librariesErrorMessage = message
        }
    }

    private func loadResumeItems(_ generation: UInt64) async {
        if let items = await fetch(generation, sample: { $0.resumeItems }, from: { try await $0.resumeItems() }) {
            resumeItems = items
        }
    }

    private func loadNextUpItems(_ generation: UInt64) async {
        if let items = await fetch(generation, sample: { $0.nextUpItems }, from: { try await $0.nextUpItems() }) {
            nextUpItems = items
        }
    }

    private func loadLatestItems(_ generation: UInt64) async {
        if let items = await fetch(generation, sample: { $0.latestItems }, from: { try await $0.latestItems() }) {
            latestItems = items
        }
    }

    private func loadFeaturedCollections(_ generation: UInt64) async {
        if let items = await fetch(generation, sample: { $0.featuredCollections }, from: { try await $0.featuredCollections() }) {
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
        let items = await fetch(
            generation,
            sample: { $0.similarItems(to: seed) },
            from: { try await $0.similarItems(to: seed.id) }
        )
        guard loadGeneration.isCurrent(generation) else { return }
        recommendedItems = (items ?? []).filter { $0.id != seed.id }
    }

    /// Returns `nil` when the items couldn't load or are no longer wanted.
    private func fetch(
        _ generation: UInt64,
        sample: @MainActor (any SampleContent) -> [JellyfinItem],
        from server: @MainActor (JellyfinClient) async throws -> [JellyfinItem]
    ) async -> [JellyfinItem]? {
        guard let client = account.client else { return nil }
        do {
            let items = if let samples = AppState.samples {
                sample(samples)
            } else {
                try await server(client)
            }
            return loadGeneration.isCurrent(generation) ? items : nil
        } catch {
            recordFailure(error, generation)
            return nil
        }
    }

    private func recordFailure(_ error: Error, _ generation: UInt64) {
        guard loadGeneration.isCurrent(generation),
              let message = account.presentableMessage(for: error) else { return }
        noticeMessage = noticeMessage ?? message
    }

#if os(tvOS)
    private func updateTopShelf(_ generation: UInt64) async {
        guard let session = account.session else {
            guard loadGeneration.isCurrent(generation) else { return }
            topShelfStore.clear()
            return
        }
        guard loadGeneration.isCurrent(generation) else { return }
        let profileID = SavedProfile.identifier(for: session)
        // Without anything to continue, new videos are more useful than a fixed picture.
        let newVideos = resumeItems.isEmpty && nextUpItems.isEmpty
            ? latestItems.filter { $0.isPlayable && $0.type != "Audio" }.prefix(8)
            : []
        let snapshot = TopShelfSnapshot(
            profileID: profileID,
            continueWatching: await topShelfEntries(from: resumeItems.prefix(8)),
            nextUp: await topShelfEntries(from: nextUpItems.prefix(8)),
            recentlyAdded: await topShelfEntries(from: newVideos)
        )
        guard loadGeneration.isCurrent(generation) else { return }
        topShelfStore.save(snapshot)
    }

    private func topShelfEntries<T: Collection>(
        from items: T
    ) async -> [TopShelfEntry] where T.Element == JellyfinItem {
        var entries: [TopShelfEntry] = []
        for item in items {
            var imageFileName: String?
            if AppState.samples == nil,
               let client = account.client,
               let data = try? await client.imageData(for: item, type: "Backdrop", maxWidth: 1_920) {
                imageFileName = topShelfStore.cacheImage(data, for: item.id)
            }
            entries.append(TopShelfEntry(
                id: item.id,
                title: item.name,
                subtitle: item.episodeLabel ?? item.remainingDuration,
                imageFileName: imageFileName
            ))
        }
        return entries
    }
#endif
}
