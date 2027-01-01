import Foundation

/// Items loaded so far from a list the server returns one page at a time.
public struct ItemPages: Equatable, Sendable {
    public static let defaultPageSize = 100
    /// How close to the end of the loaded items a viewer gets before the next page loads.
    private static let loadAheadCount = 20

    public private(set) var items: [JellyfinItem] = []
    /// Where the next page begins on the server, which can differ from the number of unique items.
    public private(set) var nextIndex = 0
    public private(set) var hasMore = true
    private var totalCount = 0
    /// Every title's identifier. Collecting them again for each page would take longer and longer.
    private var knownIDs: Set<String> = []

    public init() {}

    public mutating func append(_ page: ItemsResponse) {
        items += page.items.filter { knownIDs.insert($0.id).inserted }
        nextIndex += page.items.count
        totalCount = page.totalRecordCount
        hasMore = !page.items.isEmpty && nextIndex < page.totalRecordCount
    }

    /// The same list with its beginning brought up to date, or `nil` when it now holds other titles.
    public func refreshed(with beginning: ItemsResponse) -> ItemPages? {
        guard beginning.totalRecordCount == totalCount,
              items.prefix(beginning.items.count).map(\.id) == beginning.items.map(\.id) else { return nil }
        var pages = self
        pages.items.replaceSubrange(0..<beginning.items.count, with: beginning.items)
        return pages
    }

    public mutating func apply(_ change: ItemChange) {
        items = items.applying(change)
    }

    public func shouldLoadMore(whenShowing item: JellyfinItem) -> Bool {
        hasMore && items.suffix(Self.loadAheadCount).contains { $0.id == item.id }
    }
}
