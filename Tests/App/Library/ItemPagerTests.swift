@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct ItemPagerTests {
    private let appState = AppState.forTest()
    private let pager = ItemPager()

    @Test
    func loadsEveryPageOnce() async {
        await pager.load(appState: appState, using: library(of: 250))
        #expect(pager.items.count == ItemPages.defaultPageSize)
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

    @Test
    func moreOfAnOlderListIsNotAddedToANewerOne() async {
        let gate = AsyncStream<Void>.makeStream()
        let older = library(of: 250)
        await pager.load(appState: appState) { startIndex, limit in
            if startIndex > 0 { for await _ in gate.stream { break } }
            return try await older(startIndex, limit)
        }
        let more = Task { await pager.loadMore(appState: appState) }
        #expect(await eventually { pager.isLoadingMore })
        // Someone chose another filter meanwhile.
        await pager.load(appState: appState, reset: true) { _, _ in
            ItemsResponse(items: [Self.item("newer")], totalRecordCount: 1)
        }
        gate.continuation.yield()
        await more.value
        #expect(pager.items.map(\.id) == ["newer"])
        #expect(!pager.isLoadingMore)
    }

    @Test
    func returningToALongListOnlyChecksItsBeginning() async {
        let library = library(of: 2_000)
        await pager.load(appState: appState, using: library)
        for _ in 0..<5 { await pager.loadMore(appState: appState) }
        #expect(pager.items.count == 600)
        var limits: [Int] = []
        await pager.load(appState: appState) { startIndex, limit in
            limits.append(limit)
            return try await library(startIndex, limit)
        }
        #expect(limits == [ItemPages.defaultPageSize])
        #expect(pager.items.count == 600)
        #expect(pager.pages.hasMore)

        // A title was removed, so everything that was showing is asked for again, in parts.
        let shorter = self.library(of: 1_999)
        limits = []
        await pager.load(appState: appState) { startIndex, limit in
            limits.append(limit)
            return try await shorter(startIndex, limit)
        }
        #expect(limits == [100, 500])
        #expect(pager.items.count == 600)
    }

    @Test
    func theRestOfAListArrivesWithoutMakingItLonger() async {
        await pager.load(appState: appState, using: library(of: 1_250))
        var rest: [String] = []
        await pager.eachRemainingPage {
            rest += $0.map(\.id)
            return true
        }
        #expect(rest == (100..<1_250).map(String.init))
        #expect(pager.items.count == 100)

        var pages = 0
        await pager.eachRemainingPage { _ in
            pages += 1
            return false
        }
        #expect(pages == 1)
    }

    @Test
    func aListFromTheLastTimeStaysWhileTheLibraryIsAway() async {
        var isAway = true
        let library = library(of: 250)
        let loader: ItemPager.PageLoader = { startIndex, limit in
            if isAway { throw JellyfinClientError.notConnected }
            return try await library(startIndex, limit)
        }
        // The first two pages were seen before.
        let saved: ItemPager.PageLoader = { startIndex, limit in
            if startIndex >= 200 { throw JellyfinClientError.notConnected }
            return try await library(startIndex, limit)
        }
        await pager.load(appState: appState, saved: saved, using: loader)
        #expect(pager.items.count == 100)
        #expect(pager.errorMessage == nil)
        #expect(pager.isOutOfDate)
        await pager.loadMore(appState: appState)
        #expect(pager.items.count == 200)
        await pager.loadMore(appState: appState)
        #expect(pager.items.count == 200)
        #expect(pager.loadMoreErrorMessage != nil)

        isAway = false
        await pager.load(appState: appState, saved: saved, using: loader)
        #expect(!pager.isOutOfDate)
        #expect(pager.items.count == 200)
        #expect(pager.pages.hasMore)
    }

    @Test
    func aSlowLibraryIsShownAsItWasUntilItAnswers() async {
        let gate = AsyncStream<Void>.makeStream()
        let loading = Task {
            await pager.load(appState: appState, saved: library(of: 3)) { _, _ in
                for await _ in gate.stream { break }
                return ItemsResponse(items: ["0", "new"].map(Self.item), totalRecordCount: 2)
            }
        }
        #expect(await eventually { pager.items.count == 3 })
        #expect(!pager.isLoading)
        #expect(!pager.isOutOfDate)
        gate.continuation.yield()
        await loading.value
        #expect(pager.items.map(\.id) == ["0", "new"])
    }

    @Test
    func nothingIsSkippedWhenMoreLoadsWhileTheListIsBroughtUpToDate() async {
        let gate = AsyncStream<Void>.makeStream(), refreshGate = AsyncStream<Void>.makeStream()
        await pager.load(appState: appState, using: library(of: 900))
        await pager.loadMore(appState: appState)
        let longer = library(of: 901)
        let refresh = Task {
            await pager.load(appState: appState) { startIndex, limit in
                if startIndex == 0 { for await _ in refreshGate.stream { break } }
                if startIndex == 200 { for await _ in gate.stream { break } }
                return try await longer(startIndex, limit)
            }
        }
        #expect(await stays(for: .milliseconds(50)) { pager.items.count == 200 })
        let more = Task { await pager.loadMore(appState: appState) }
        #expect(await eventually { pager.isLoadingMore })
        refreshGate.continuation.yield()
        await refresh.value
        // The list is longer now, so what's still on its way belongs in the middle of it.
        #expect(pager.items.count == 600)
        gate.continuation.yield()
        await more.value
        await pager.loadAll(appState: appState)
        #expect(pager.items.map(\.id) == (0..<901).map(String.init))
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
