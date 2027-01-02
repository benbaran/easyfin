import CinewispCore
import Observation

/// What the page of a movie, show, or episode shows, and what its buttons change.
@MainActor
@Observable
final class TitlePageModel {
    /// Longer seasons continue on their own page.
    private static let episodeLimit = 100
    /// How long a page stays as short as the list knew it before the page from the last time appears.
    private static let patience = Duration.milliseconds(500)

    private var page: TitlePage
    private(set) var isUpdating = false
    private(set) var errorMessage: String?
    /// Whether the library told something about the title since the page opened.
    private var hasNews = false

    init(item: JellyfinItem) {
        page = TitlePage(item: item)
    }

    var item: JellyfinItem { page.item }
    var similarItems: [JellyfinItem] { page.similarItems }
    var seasons: [JellyfinItem] { page.seasons }
    var season: JellyfinItem? { page.season }
    var episodes: [JellyfinItem] { page.episodes }
    var extras: [JellyfinItem] { page.extras }
    private var episodeToPlay: JellyfinItem? { page.episodeToPlay }

    var isShow: Bool { item.type == "Series" }
    var isPlayed: Bool { item.userData?.played == true }
    var isFavorite: Bool { item.userData?.isFavorite == true }

    /// The title that Play starts: a show's next episode, or this title.
    var playableItem: JellyfinItem? { isShow ? episodeToPlay : item }

    var playTitle: String { playTitle(number: playableItem?.episodeNumber) }

    /// The same in whole words, for people who hear it.
    var spokenPlayTitle: String { playTitle(number: playableItem?.spokenEpisodeNumber) }

    private func playTitle(number: String?) -> String {
        let action = playableItem?.hasProgress == true ? "Resume" : "Play"
        guard isShow, let number else { return action }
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
        if let kept = appState.titlePages.page(for: item.id) {
            page = kept
            hasNews = true
        }
        let waiting = Task {
            try? await Task.sleep(for: Self.patience)
            await showSavedPage(appState: appState)
        }
        defer { waiting.cancel() }
        let revision = appState.account.revision
        do {
            try await loadDetails(with: client)
            errorMessage = nil
            await loadEpisodes(with: client)
            if !Task.isCancelled, appState.account.revision == revision {
                appState.titlePages.keep(page)
            }
        } catch {
            await showSavedPage(appState: appState)
            show(error, appState: appState)
        }
    }

    /// Fills the page with what it showed last, until the library answers.
    private func showSavedPage(appState: AppState) async {
        guard !hasNews, !Task.isCancelled else { return }
        let saved = TitlePageModel(item: item)
        await appState.account.recall {
            try await saved.loadDetails(with: $0)
            await saved.loadEpisodes(with: $0)
        }
        guard !hasNews, !Task.isCancelled else { return }
        page = saved.page
    }

    /// Shows a change that was made here or anywhere else in the app.
    func apply(_ change: ItemChange) {
        if change.itemID == item.id {
            page.item = item.copy(userData: change.userData)
        }
        page.similarItems = similarItems.applying(change)
        page.seasons = seasons.applying(change)
        page.episodes = episodes.applying(change)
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
        if let message = appState.handleFailure(error) {
            errorMessage = message
        }
    }

    private func loadDetails(with client: JellyfinClient) async throws {
        let itemID = item.id
        async let details = client.item(id: itemID)
        async let similar = client.similarItems(to: itemID)
        async let extras = client.extras(for: itemID)
        page.item = try await details
        hasNews = true
        if item.isSplit {
            // The library only says how long the first part is.
            page.item.totalTicks = try? await client.length(of: item)
        }
        page.similarItems = try await similar
        page.extras = await extras
        if isShow {
            let found = try await client.seasons(for: itemID)
            page.seasons = found
            page.episodeToPlay = try await client.episodeToPlay(in: item, seasons: found)
        } else if let seriesID = item.seriesID, item.type == "Episode" {
            page.seasons = try await client.seasons(for: seriesID)
        }
    }

    /// Without its episodes, a show still lists its seasons.
    private func loadEpisodes(with client: JellyfinClient) async {
        let number = isShow ? episodeToPlay?.parentIndexNumber : item.parentIndexNumber
        guard let current = seasons.first(where: { $0.indexNumber == number }) ?? seasons.first else { return }
        guard let list = try? await client.itemPage(parentID: current.id, limit: Self.episodeLimit), !Task.isCancelled else { return }
        page.season = current
        page.episodes = list.items
    }
}
