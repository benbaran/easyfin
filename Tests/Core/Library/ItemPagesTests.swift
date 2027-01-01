@testable import CinewispCore
import Testing

struct ItemPagesTests {
    @Test
    func addsPagesUntilEverythingIsLoaded() {
        var pages = ItemPages()
        #expect(pages.hasMore)
        pages.append(page(0..<100, total: 130))
        #expect(pages.items.count == 100)
        #expect(pages.nextIndex == 100)
        #expect(pages.hasMore)
        pages.append(page(100..<130, total: 130))
        #expect(pages.items.count == 130)
        #expect(!pages.hasMore)
    }

    @Test
    func aRefreshedBeginningKeepsTheRestUnlessTitlesChanged() throws {
        var pages = ItemPages()
        pages.append(page(0..<10, total: 30))
        pages.append(page(10..<20, total: 30))
        let refreshed = try #require(pages.refreshed(with: page(0..<10, total: 30)))
        #expect(refreshed.items.count == 20)
        #expect(refreshed.nextIndex == 20)
        #expect(refreshed.hasMore)
        #expect(pages.refreshed(with: page(0..<10, total: 31)) == nil)
        #expect(pages.refreshed(with: page(1..<11, total: 30)) == nil)
    }

    @Test
    func skipsRepeatedItemsWithoutLosingItsPlace() {
        var pages = ItemPages()
        pages.append(page(0..<10, total: 30))
        pages.append(page(5..<15, total: 30))
        #expect(pages.items.map(\.id) == (0..<15).map(String.init))
        #expect(pages.nextIndex == 20)
    }

    @Test
    func stopsWhenTheServerReturnsAnEmptyPage() {
        var pages = ItemPages()
        pages.append(page(0..<0, total: 50))
        #expect(!pages.hasMore)
    }

    @Test
    func loadsAheadOnlyNearTheEnd() {
        var pages = ItemPages()
        pages.append(page(0..<100, total: 200))
        #expect(!pages.shouldLoadMore(whenShowing: item(10)))
        #expect(pages.shouldLoadMore(whenShowing: item(90)))
        pages.append(page(100..<200, total: 200))
        #expect(!pages.shouldLoadMore(whenShowing: item(199)))
    }

    /// Going through a very large library must not get slower with every page.
    @Test
    func aVeryLargeLibraryStaysQuick() throws {
        let count = 20_000, size = ItemPages.defaultPageSize
        let pages = stride(from: 0, to: count, by: size).map { page($0..<$0 + size, total: count) }
        var list = ItemPages()
        // The quickest of three, because a busy machine can hold up any one of them.
        let times = (0..<3).map { _ in
            list = ItemPages()
            return ContinuousClock().measure { pages.forEach { list.append($0) } }
        }
        #expect(list.items.count == count)
        #expect(!list.hasMore)
        // It takes about 20 milliseconds, and took a second when every page looked at all the titles before it.
        #expect(try #require(times.min()) < .milliseconds(500))
    }

    private func page(_ range: Range<Int>, total: Int) -> ItemsResponse {
        ItemsResponse(items: range.map(item), totalRecordCount: total)
    }

    private func item(_ number: Int) -> JellyfinItem {
        JellyfinItem(
            id: String(number), name: "Item \(number)", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }
}
