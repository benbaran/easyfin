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

    public init() {}

    public mutating func append(_ page: ItemsResponse) {
        let knownIDs = Set(items.map(\.id))
        items += page.items.filter { !knownIDs.contains($0.id) }
        nextIndex += page.items.count
        hasMore = !page.items.isEmpty && nextIndex < page.totalRecordCount
    }

    public mutating func apply(_ change: ItemChange) {
        items = items.applying(change)
    }

    public func shouldLoadMore(whenShowing item: JellyfinItem) -> Bool {
        hasMore && items.suffix(Self.loadAheadCount).contains { $0.id == item.id }
    }
}
