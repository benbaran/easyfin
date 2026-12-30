import CinewispCore

/// Everything on the page of a movie, show, or episode.
struct TitlePage {
    /// The title as the list knew it, until everything about it arrives.
    var item: JellyfinItem
    var similarItems: [JellyfinItem] = []
    var seasons: [JellyfinItem] = []
    /// The season someone is watching, with its episodes.
    var season: JellyfinItem?
    var episodes: [JellyfinItem] = []
    var extras: [JellyfinItem] = []
    /// The episode a show's Play button starts.
    var episodeToPlay: JellyfinItem?

    func shows(_ itemID: String) -> Bool {
        item.id == itemID || episodeToPlay?.id == itemID || (similarItems + seasons + episodes).contains { $0.id == itemID }
    }
}

/// Keeps the pages someone just visited, so they open at once. They still ask the library for news.
@MainActor
final class TitlePages {
    private static let limit = 20

    private let lifetime: Duration
    /// The page used last is at the end.
    private var pages: [(page: TitlePage, savedAt: ContinuousClock.Instant)] = []

    init(lifetime: Duration = .seconds(5 * 60)) {
        self.lifetime = lifetime
    }

    func page(for itemID: String) -> TitlePage? {
        guard let kept = pages.first(where: { $0.page.item.id == itemID }), .now - kept.savedAt < lifetime else { return nil }
        return kept.page
    }

    func keep(_ page: TitlePage) {
        pages.removeAll { $0.page.item.id == page.item.id }
        pages.append((page, .now))
        pages.removeFirst(max(pages.count - Self.limit, 0))
    }

    /// Watching or marking something can change what a page offers to play, so those pages load again.
    func forget(showing itemID: String) {
        pages.removeAll { $0.page.shows(itemID) }
    }

    func clear() {
        pages = []
    }
}
