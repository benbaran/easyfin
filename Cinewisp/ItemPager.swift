import Observation
import SwiftUI

/// Loads a long list one page at a time and ignores results that arrive after the list changed.
@MainActor
@Observable
final class ItemPager {
    typealias PageLoader = @MainActor (_ startIndex: Int, _ limit: Int) async throws -> ItemsResponse

    private(set) var pages = ItemPages()
    private(set) var isLoading: Bool
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    private(set) var loadMoreErrorMessage: String?
    private var generation = RequestGeneration()
    private var loader: PageLoader?

    var items: [JellyfinItem] { pages.items }

    /// - Parameter startsLoading: Whether to show loading before the first request begins.
    init(startsLoading: Bool = false) {
        isLoading = startsLoading
    }

    /// Loads the first page. Without `reset`, a list that's already showing refreshes in place,
    /// so returning to it keeps the viewer's position.
    func load(appState: AppState, reset: Bool = false, using loader: @escaping PageLoader) async {
        let current = generation.begin()
        let isRefresh = !reset && !pages.items.isEmpty
        self.loader = loader
        isLoading = !isRefresh
        isLoadingMore = false
        loadMoreErrorMessage = nil
        do {
            let page = try await loader(0, isRefresh ? pages.nextIndex : AppState.itemPageSize)
            guard generation.isCurrent(current) else { return }
            var firstPage = ItemPages()
            firstPage.append(page)
            pages = firstPage
            errorMessage = nil
        } catch {
            guard generation.isCurrent(current) else { return }
            // A stopped request loads again when the screen returns.
            guard let message = appState.presentableMessage(for: error) else { return }
            // Keep what's already on screen when only a refresh failed.
            if !isRefresh {
                pages = ItemPages()
                errorMessage = message
            }
        }
        isLoading = false
    }

    func loadMore(appState: AppState) async {
        guard let loader, pages.hasMore, !isLoading, !isLoadingMore else { return }
        let current = generation.current
        isLoadingMore = true
        loadMoreErrorMessage = nil
        do {
            let page = try await loader(pages.nextIndex, AppState.itemPageSize)
            guard generation.isCurrent(current) else { return }
            pages.append(page)
        } catch {
            guard generation.isCurrent(current) else { return }
            loadMoreErrorMessage = appState.presentableMessage(for: error)
        }
        isLoadingMore = false
    }

    /// Loads everything that's left, for actions such as Play All.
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
                .buttonStyle(.bordered)
                .accessibilityIdentifier("load-more-retry")
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
    }
}

extension View {
    /// Loads the next page when an item near the end of the list appears.
    func loadsMore(from pager: ItemPager, after item: JellyfinItem, appState: AppState) -> some View {
        onAppear {
            guard pager.pages.shouldLoadMore(whenShowing: item) else { return }
            Task { await pager.loadMore(appState: appState) }
        }
    }
}
