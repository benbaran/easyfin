import CinewispCore
import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var path = NavigationPath()
#if os(tvOS)
    @FocusState private var focusedCardID: String?
    @State private var lastHighlightedItem: JellyfinItem?
    /// Whether the large title is on the screen, which should match the picture behind it.
    @State private var showsHeroTitle = true
#endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if appState.home.libraries.isEmpty, let error = appState.home.librariesErrorMessage {
                    PrimaryErrorView(
                        title: "Couldn't load your library",
                        message: error
                    ) {
                        Task { await appState.home.load() }
                    }
                } else if appState.home.libraries.isEmpty, appState.home.hasLoadedLibraries {
                    EmptyLibraryView {
                        Task { await appState.home.load() }
                    }
                } else if appState.home.libraries.isEmpty {
                    LoadingStateView("Loading your library…")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                            if let hero {
                                heroView(hero)
                            }
                            if let notice = appState.home.noticeMessage {
                                NoticeView(title: appState.home.noticeTitle, message: notice) {
                                    Task { await appState.home.load() }
                                }
                                .accessibilityIdentifier("home-notice")
                                .padding(.horizontal, Style.margin)
                            }
                            if let days = appState.purchases.access.daysToMention, appState.purchases.isOffered {
                                Button {
                                    appState.nowPlaying.showOffer()
                                } label: {
                                    Label(TrialText.remaining(days), systemImage: "clock")
                                        .font(.subheadline)
                                        .frame(minHeight: Style.buttonHeight)
                                }
                                .quietButton()
                                .padding(.horizontal, Style.margin)
                                .accessibilityIdentifier("trial-reminder")
                            }
                            if !remainingResumeItems.isEmpty {
                                CardRow(title: "Continue Watching", items: remainingResumeItems, shape: .wide) {
                                    ForEach(remainingResumeItems) { item in
                                        playCard(
                                            item,
                                            identifier: "continue-watching-\(item.id)",
                                            isInContinueWatching: true
                                        )
                                    }
                                }
                            }
                            if !remainingNextUpItems.isEmpty {
                                CardRow(title: "Next Up", items: remainingNextUpItems, shape: .wide) {
                                    ForEach(remainingNextUpItems) { item in
                                        playCard(item, identifier: "next-up-\(item.id)")
                                    }
                                }
                            }
                            librariesRow
                            ForEach(appState.home.recentlyAdded) { row in
                                recentlyAddedRow(row)
                            }
                            if !appState.home.recommendedItems.isEmpty {
                                CardRow(title: "Recommended for You", items: appState.home.recommendedItems, shape: .recent) {
                                    ForEach(appState.home.recommendedItems) { item in
                                        pageCard(item, identifier: "recommended-\(item.id)")
                                    }
                                }
                            }
                            if hasNoRows, appState.home.noticeMessage == nil {
                                MessageView(
                                    "Find something to watch",
                                    systemImage: "square.grid.2x2",
                                    message: "Choose Browse to see everything in your library."
                                )
                            }
                        }
                        .padding(.vertical, hero == nil ? Style.panelPadding : 0)
                        .padding(.bottom)
                    }
#if os(iOS)
                    // The picture reaches the top of the screen, behind the time and the Profile button.
                    .ignoresSafeArea(edges: hero == nil ? [] : .top)
                    .fadesBehindTopBar()
#endif
                }
            }
            .mainTitle("Home", hasTopPicture: hero != nil)
#if os(tvOS)
            .overScene {
                // A message about a problem needs a calm background.
                if !appState.home.libraries.isEmpty {
                    SceneBackground(
                        item: highlightedItem,
                        client: appState.client,
                        isDimmed: focusedCardID != nil && focusedCardID != hero?.identifier && focusedCardID != "hero-details"
                    )
                }
            }
            .onChange(of: focusedCardID) { _, identifier in
                if let item = identifier.flatMap(item(identifier:)) {
                    lastHighlightedItem = item
                }
            }
            .defaultFocus($focusedCardID, hero?.identifier)
#endif
            .cinewispNavigationDestination()
            .refreshable {
                await appState.home.load()
            }
        }
        .onChange(of: appState.outsideRequests.titleToShow, initial: true) { _, title in
            guard let title else { return }
            path = NavigationPath([title])
            appState.outsideRequests.titleToShow = nil
        }
        .task {
            await appState.home.loadIfNeeded()
        }
    }

    private struct Hero {
        let item: JellyfinItem
        let identifier: String
    }

    /// What someone was watching last, or else what comes next. Very large text doesn't fit over a picture.
    private var hero: Hero? {
        guard !dynamicTypeSize.isAccessibilitySize else { return nil }
        if let item = appState.home.resumeItems.first {
            return Hero(item: item, identifier: "continue-watching-\(item.id)")
        }
        return appState.home.nextUpItems.first.map {
            Hero(item: $0, identifier: "next-up-\($0.id)")
        }
    }

    private var remainingResumeItems: [JellyfinItem] {
        appState.home.resumeItems.filter { $0.id != hero?.item.id }
    }

    private var remainingNextUpItems: [JellyfinItem] {
        appState.home.nextUpItems.filter { $0.id != hero?.item.id }
    }

    private func heroView(_ hero: Hero) -> some View {
#if os(tvOS)
        HomeHeroView(item: hero.item, identifier: hero.identifier, showDetails: {
            path.append(hero.item)
        }, focus: $focusedCardID)
        .onGeometryChange(for: Bool.self) {
            $0.frame(in: .global).minY > -(Style.heroTopSpace + Style.titleLogoHeight)
        } action: { showsHeroTitle = $0 }
#else
        HomeHeroView(item: hero.item, identifier: hero.identifier) {
            path.append(hero.item)
        }
#endif
    }

#if os(tvOS)
    private var highlightedItem: JellyfinItem? {
        if showsHeroTitle, let hero { return hero.item }
        return lastHighlightedItem ?? hero?.item ?? appState.home.latestItems.first
    }

    /// The title behind a highlighted card. Libraries keep the picture that's already there.
    private func item(identifier: String) -> JellyfinItem? {
        let home = appState.home
        if identifier == "hero-details" { return hero?.item }
        let rows = [
            ("continue-watching-", home.resumeItems), ("next-up-", home.nextUpItems),
            ("recently-added-", home.latestItems), ("recommended-", home.recommendedItems)
        ]
        for (prefix, items) in rows where identifier.hasPrefix(prefix) {
            return items.first { prefix + $0.id == identifier }
        }
        return nil
    }
#endif

    private var librariesRow: some View {
        CardRow(title: "Libraries") {
            ForEach(appState.home.libraries) { library in
                NavigationLink(value: library) {
                    LibraryCard(library: library)
                }
                .cardButton()
                .accessibilityIdentifier("home-library-\(library.id)")
#if os(tvOS)
                .focused($focusedCardID, equals: "home-library-\(library.id)")
#endif
            }
        }
    }

    private func recentlyAddedRow(_ row: RecentlyAdded) -> some View {
        CardRow(items: row.items, shape: .recent) {
            SectionLink(title: row.title, value: CinewispPage.recentlyAdded(title: row.title, libraryID: row.library.id))
                .accessibilityIdentifier("see-all-recent-\(row.id)")
#if os(tvOS)
                .focused($focusedCardID, equals: "see-all-recent-\(row.id)")
#endif
        } cards: {
            ForEach(row.items) { item in
                pageCard(item, identifier: "recently-added-\(item.id)")
            }
        }
    }

    /// A poster opens its page here like everywhere else. Only the wide pictures with a play symbol start right away.
    private func pageCard(_ item: JellyfinItem, identifier: String) -> some View {
        NavigationLink(value: item) {
            MediaCard(item: item, client: appState.client, shape: .recent)
        }
        .cardButton()
        .itemMenu(item)
        .accessibilityIdentifier(identifier)
#if os(tvOS)
        .focused($focusedCardID, equals: identifier)
#endif
    }

    private func playCard(
        _ item: JellyfinItem,
        identifier: String,
        isInContinueWatching: Bool = false
    ) -> some View {
        Button {
            appState.nowPlaying.play(item)
        } label: {
            MediaCard(item: item, client: appState.client, shape: .wide, showsProgress: isInContinueWatching)
        }
        .cardButton()
        .itemMenu(item, isInContinueWatching: isInContinueWatching) {
            path.append(item)
        }
        .accessibilityIdentifier(identifier)
#if os(tvOS)
        .focused($focusedCardID, equals: identifier)
#endif
    }

    private var hasNoRows: Bool {
        appState.home.resumeItems.isEmpty && appState.home.nextUpItems.isEmpty
            && appState.home.recentlyAdded.isEmpty && appState.home.recommendedItems.isEmpty
    }
}
