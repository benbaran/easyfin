import CinewispCore
import Observation

/// What the page of a movie, show, or episode shows, and what its buttons change.
@MainActor
@Observable
final class TitlePageModel {
    /// Longer seasons continue on their own page.
    private static let episodeLimit = 100

    /// The title as the list knew it, until everything about it arrives.
    private(set) var item: JellyfinItem
    private(set) var similarItems: [JellyfinItem] = []
    private(set) var seasons: [JellyfinItem] = []
    /// The season someone is watching, with its episodes.
    private(set) var season: JellyfinItem?
    private(set) var episodes: [JellyfinItem] = []
    private(set) var extras: [JellyfinItem] = []
    private(set) var isUpdating = false
    private(set) var errorMessage: String?
    /// The episode a show's Play button starts.
    private var episodeToPlay: JellyfinItem?

    init(item: JellyfinItem) {
        self.item = item
    }

    var isShow: Bool { item.type == "Series" }
    var isPlayed: Bool { item.userData?.played == true }
    var isFavorite: Bool { item.userData?.isFavorite == true }

    /// The title that Play starts: a show's next episode, or this title.
    var playableItem: JellyfinItem? { isShow ? episodeToPlay : item }

    var playTitle: String {
        guard let playableItem else { return "Play" }
        let action = playableItem.hasProgress ? "Resume" : "Play"
        guard isShow, let number = playableItem.episodeNumber else { return action }
        return "\(action) \(number)"
    }

    /// The rest of the season. The page itself is about this one.
    var otherEpisodes: [JellyfinItem] { episodes.filter { $0.id != item.id } }

    /// The episode to bring into view: the next one of a show, or the one after this.
    var nextEpisodeID: String? {
        if isShow { return episodeToPlay?.id }
        guard let index = episodes.firstIndex(where: { $0.id == item.id }) else { return nil }
        return episodes.dropFirst(index + 1).first?.id ?? otherEpisodes.last?.id
    }

    func load(appState: AppState) async {
        guard let client = appState.client else { return }
        do {
            if let samples = AppState.samples {
                loadSample(from: samples)
            } else {
                try await loadDetails(with: client)
            }
            errorMessage = nil
            await loadEpisodes(with: client)
        } catch {
            show(error, appState: appState)
        }
    }

    /// Shows a change that was made here or anywhere else in the app.
    func apply(_ change: ItemChange) {
        if change.itemID == item.id {
            item = item.copy(userData: change.userData)
        }
        similarItems = similarItems.applying(change)
        seasons = seasons.applying(change)
        episodes = episodes.applying(change)
    }

    /// Marks the title as watched, or as not watched.
    func togglePlayed(appState: AppState) async {
        await update(appState: appState) { try await $0.setPlayed(!self.isPlayed, for: self.item) }
    }

    func toggleFavorite(appState: AppState) async {
        await update(appState: appState) { try await $0.setFavorite(!self.isFavorite, for: self.item) }
    }

    private func update(appState: AppState, _ action: (ItemActions) async throws -> Void) async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        do {
            try await action(appState.actions)
            errorMessage = nil
        } catch {
            show(error, appState: appState)
        }
    }

    private func show(_ error: any Error, appState: AppState) {
        if let message = appState.presentableMessage(for: error) {
            errorMessage = message
        }
    }

    private func loadSample(from samples: any SampleContent) {
        let listed = item
        item = samples.details(for: listed)
        similarItems = samples.similarItems(to: listed)
        extras = samples.extras(for: listed)
        if isShow {
            seasons = samples.seasons(of: listed)
            episodeToPlay = samples.episodeToPlay(in: listed)
        }
    }

    private func loadDetails(with client: JellyfinClient) async throws {
        let itemID = item.id
        async let details = client.item(id: itemID)
        async let similar = client.similarItems(to: itemID)
        async let extras = client.extras(for: itemID)
        item = try await details
        similarItems = try await similar
        self.extras = await extras
        if isShow {
            let found = try await client.seasons(for: itemID)
            seasons = found
            episodeToPlay = try await client.episodeToPlay(in: item, seasons: found)
        } else if let seriesID = item.seriesID, item.type == "Episode" {
            seasons = try await client.seasons(for: seriesID)
        }
    }

    /// Without its episodes, a show still lists its seasons.
    private func loadEpisodes(with client: JellyfinClient) async {
        let number = isShow ? episodeToPlay?.parentIndexNumber : item.parentIndexNumber
        guard let current = seasons.first(where: { $0.indexNumber == number }) ?? seasons.first else { return }
        let page = if let samples = AppState.samples {
            samples.itemPage(parentID: current.id, filters: .defaults, startIndex: 0, limit: Self.episodeLimit)
        } else {
            try? await client.itemPage(parentID: current.id, limit: Self.episodeLimit)
        }
        guard let page, !Task.isCancelled else { return }
        season = current
        episodes = page.items
    }
}
