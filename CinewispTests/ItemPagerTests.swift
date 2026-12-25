@testable import Cinewisp
import Foundation
import Testing

@MainActor
struct ItemPagerTests {
    private let appState = AppState(credentialStore: CredentialStore(dataStore: MemoryCredentials()))
    private let pager = ItemPager()

    @Test
    func loadsEveryPageOnce() async {
        await pager.load(appState: appState, using: library(of: 250))
        #expect(pager.items.count == AppState.itemPageSize)
        await pager.loadAll(appState: appState)
        #expect(pager.items.map(\.id) == (0..<250).map(String.init))
        #expect(!pager.pages.hasMore)
    }

    @Test
    func aFailedPageKeepsWhatIsShownAndCanBeRetried() async {
        let library = library(of: 150)
        var shouldFail = true
        await pager.load(appState: appState) { startIndex, limit in
            if startIndex > 0, shouldFail { throw JellyfinClientError.requestFailed(500) }
            return try await library(startIndex, limit)
        }
        await pager.loadMore(appState: appState)
        #expect(pager.items.count == 100)
        #expect(pager.loadMoreErrorMessage != nil)

        shouldFail = false
        await pager.loadMore(appState: appState)
        #expect(pager.items.count == 150)
        #expect(pager.loadMoreErrorMessage == nil)
    }

    @Test
    func aFailedRefreshKeepsTheList() async {
        await pager.load(appState: appState, using: library(of: 10))
        await pager.load(appState: appState) { _, _ in throw JellyfinClientError.requestFailed(500) }
        #expect(pager.items.count == 10)
        #expect(pager.errorMessage == nil)
        #expect(!pager.isLoading)
    }

    @Test
    func anOlderResultDoesNotReplaceANewerOne() async {
        let gate = AsyncStream<Void>.makeStream()
        let older = Task {
            await pager.load(appState: appState, reset: true) { _, _ in
                for await _ in gate.stream { break }
                return ItemsResponse(items: [Self.item("older")], totalRecordCount: 1)
            }
        }
        #expect(await eventually { pager.isLoading })
        await pager.load(appState: appState, reset: true) { _, _ in
            ItemsResponse(items: [Self.item("newer")], totalRecordCount: 1)
        }
        gate.continuation.yield()
        await older.value
        #expect(pager.items.map(\.id) == ["newer"])
        #expect(!pager.isLoading)
    }

    private func library(of count: Int) -> ItemPager.PageLoader {
        { startIndex, limit in
            let page = (startIndex..<min(startIndex + limit, count)).map { Self.item(String($0)) }
            return ItemsResponse(items: page, totalRecordCount: count)
        }
    }

    private static func item(_ id: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }
}
