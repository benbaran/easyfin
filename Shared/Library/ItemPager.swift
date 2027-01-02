import CinewispCore
import Observation
import SwiftUI

/// Loads a long list one page at a time and ignores results that arrive after the list changed.
@MainActor
@Observable
final class ItemPager {
    typealias PageLoader = @MainActor (_ startIndex: Int, _ limit: Int) async throws -> ItemsResponse

    /// For items that nobody waits to see.
    private static let largePageSize = 500
    /// How long someone looks at a loading screen before the list from the last time takes its place.
    private static let patience = Duration.milliseconds(500)

    private(set) var pages = ItemPages()
    private(set) var isLoading: Bool
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    private(set) var loadMoreErrorMessage: String?
    /// Whether the list is from the last time, because the library didn't answer.
    private(set) var isOutOfDate = false
    /// Whether the library confirmed nothing of this list yet.
    private var showsSavedItems = false
    private var generation = RequestGeneration()
    private var loader: PageLoader?
    private var savedLoader: PageLoader?
    private var cards: MediaCard.Shape?

    var items: [JellyfinItem] { pages.items }

    /// - Parameter startsLoading: Whether to show loading before the first request begins.
    init(startsLoading: Bool = false) {
        isLoading = startsLoading
    }

    /// Loads the first page. Without `reset`, a list that's already showing refreshes in place,
    /// so returning to it keeps the viewer's position.
    /// - Parameters:
    ///   - cards: How the items appear, so their pictures can be ready before someone scrolls to them.
    ///   - savedLoader: Answers with the pages from the last time, for while the library is slow or away.
    func load(
        appState: AppState,
        reset: Bool = false,
        cards: MediaCard.Shape? = nil,
        saved savedLoader: PageLoader? = nil,
        using loader: @escaping PageLoader
    ) async {
        let current = generation.begin()
        let hadItems = !reset && !pages.items.isEmpty
        self.loader = loader
        self.savedLoader = savedLoader
        self.cards = cards
        isLoading = !hadItems
        isLoadingMore = false
        loadMoreErrorMessage = nil
        // What was saved of another list says nothing about this one.
        showsSavedItems = showsSavedItems && !reset
        isOutOfDate = isOutOfDate && !reset
        let waiting = Task {
            try? await Task.sleep(for: Self.patience)
            await showSavedItems(instead: current)
        }
        defer { waiting.cancel() }
        do {
            let page = try await loader(0, ItemPages.defaultPageSize)
            guard generation.isCurrent(current) else { return }
            waiting.cancel()
            // The list from the last time may be there by now, and someone may have scrolled.
            let isRefresh = hadItems || showsSavedItems
            var loaded = ItemPages()
            if isRefresh, let refreshed = pages.refreshed(with: page) {
                loaded = refreshed
            } else {
                loaded.append(page)
                // Titles were added or removed. Loads as far as before, so the viewer's position still exists.
                while isRefresh, loaded.hasMore, loaded.nextIndex < pages.nextIndex {
                    loaded.append(try await loader(loaded.nextIndex, Self.largePageSize))
                    guard generation.isCurrent(current) else { return }
                }
            }
            pages = loaded
            errorMessage = nil
            showsSavedItems = false
            isOutOfDate = false
            preparePictures(of: page.items, appState: appState)
        } catch {
            guard generation.isCurrent(current) else { return }
            // A stopped request loads again when the screen returns.
            guard let message = appState.handleFailure(error) else { return }
            await showSavedItems(instead: current)
            guard generation.isCurrent(current) else { return }
            if showsSavedItems {
                isOutOfDate = true
            } else if !hadItems {
                // Otherwise only a refresh failed, and what's on screen stays.
                pages = ItemPages()
                errorMessage = message
            }
        }
        isLoading = false
    }

    /// Ends the loading screen with what was there the last time. Does nothing once there's something to see.
    private func showSavedItems(instead current: UInt64) async {
        guard isLoading, !Task.isCancelled, let page = try? await savedLoader?(0, ItemPages.defaultPageSize),
              isLoading, !Task.isCancelled, generation.isCurrent(current), !page.items.isEmpty else { return }
        pages = ItemPages()
        pages.append(page)
        errorMessage = nil
        showsSavedItems = true
        isLoading = false
    }

    func loadMore(appState: AppState) async {
        guard let loader, pages.hasMore, !isLoading, !isLoadingMore else { return }
        let current = generation.current, start = pages.nextIndex
        // Bringing the list up to date can change where it ends.
        func stillFits() -> Bool { generation.isCurrent(current) && pages.nextIndex == start }
        isLoadingMore = true
        loadMoreErrorMessage = nil
        defer {
            if generation.isCurrent(current) {
                isLoadingMore = false
            }
        }
        do {
            let page = try await loader(start, ItemPages.defaultPageSize)
            guard stillFits() else { return }
            pages.append(page)
            preparePictures(of: page.items, appState: appState)
        } catch {
            guard generation.isCurrent(current) else { return }
            let message = appState.handleFailure(error)
            let saved = try? await savedLoader?(start, ItemPages.defaultPageSize)
            guard stillFits() else { return }
            if let saved, !saved.items.isEmpty {
                pages.append(saved)
            } else {
                loadMoreErrorMessage = message
            }
        }
    }

    private func preparePictures(of items: [JellyfinItem], appState: AppState) {
        guard let cards else { return }
        appState.pictures.prepare(items, as: cards)
    }

    /// Passes on everything after what's loaded, without making the list on screen longer.
    /// - Parameter use: Returns whether to continue.
    func eachRemainingPage(_ use: @MainActor ([JellyfinItem]) -> Bool) async {
        guard let loader else { return }
        var rest = pages
        while rest.hasMore, let page = try? await loader(rest.nextIndex, Self.largePageSize) {
            let count = rest.items.count
            rest.append(page)
            guard use(Array(rest.items.dropFirst(count))) else { return }
        }
    }

    /// Loads everything that's left, for actions such as Download Season.
    func loadAll(appState: AppState) async {
        while pages.hasMore, !isLoadingMore, loadMoreErrorMessage == nil, !Task.isCancelled {
            await loadMore(appState: appState)
        }
    }

    func apply(_ change: ItemChange) {
        pages.apply(change)
    }

    func clear() {
        _ = generation.begin()
        loader = nil
        savedLoader = nil
        showsSavedItems = false
        isOutOfDate = false
        pages = ItemPages()
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        loadMoreErrorMessage = nil
    }
}

/// Shown under a long list while more items load, or when they couldn't.
struct PageFooter: View {
    @Environment(AppState.self) private var appState
    let pager: ItemPager

    var body: some View {
        if pager.isLoadingMore {
            ProgressView("Loading more…")
                .frame(maxWidth: .infinity)
                .padding()
        } else if let message = pager.loadMoreErrorMessage {
            VStack(spacing: Style.spacing) {
                Text(message)
                    .foregroundStyle(Style.detail)
                    .multilineTextAlignment(.center)
                Button("Try Again") {
                    Task { await pager.loadMore(appState: appState) }
                }
                .quietButton()
                .accessibilityIdentifier("load-more-retry")
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
    }
}

extension View {
    /// Says below a list that it's from the last time, because the library doesn't answer.
    func notesSavedItems(in pager: ItemPager, retry: @escaping () async -> Void) -> some View {
        notesSavedItems(pager.isOutOfDate, retry: retry)
    }

    func notesSavedItems(_ isOutOfDate: Bool, retry: @escaping () async -> Void) -> some View {
        safeAreaInset(edge: .bottom) {
            if isOutOfDate {
                NoticeView(title: "Can't reach your library", message: "This is what was here last time.") {
                    Task { await retry() }
                }
                .padding(.horizontal, Style.margin)
                .padding(.bottom, Style.spacing)
                .accessibilityIdentifier("saved-items-notice")
            }
        }
    }

    /// Loads the next page when an item near the end of the list appears.
    func loadsMore(from pager: ItemPager, after item: JellyfinItem, appState: AppState) -> some View {
        onAppear {
            guard pager.pages.shouldLoadMore(whenShowing: item) else { return }
            Task { await pager.loadMore(appState: appState) }
        }
    }
}
