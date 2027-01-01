import CinewispCore
import SwiftUI

/// What to continue, what's new, and what someone may like. The library itself is in the sidebar.
struct MacHomeView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let home = appState.home
        Group {
            if home.libraries.isEmpty, let error = home.librariesErrorMessage {
                PrimaryErrorView(title: "Couldn't load your library", message: error) { reload() }
            } else if home.libraries.isEmpty, home.hasLoadedLibraries {
                EmptyLibraryView { reload() }
            } else if home.libraries.isEmpty {
                LoadingStateView("Loading your library…")
            } else {
                rows
            }
        }
        .mainTitle("Home")
    }

    private var rows: some View {
        let home = appState.home
        return ScrollView {
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                if let notice = home.noticeMessage {
                    NoticeView(title: appState.home.noticeTitle, message: notice) { reload() }
                        .padding(.horizontal, Style.margin)
                }
                if let days = appState.purchases.access.daysToMention, appState.purchases.isOffered {
                    Button(TrialText.remaining(days)) { appState.nowPlaying.showOffer() }
                        .quietButton()
                        .padding(.horizontal, Style.margin)
                }
                playRow("Continue Watching", home.resumeItems, isInContinueWatching: true)
                playRow("Next Up", home.nextUpItems)
                ForEach(home.recentlyAdded) { row in
                    CardRow(items: row.items, shape: .recent) {
                        SectionLink(title: row.title, value: CinewispPage.recentlyAdded(title: row.title, libraryID: row.library.id))
                    } cards: { pageCards(row.items) }
                }
                if !home.recommendedItems.isEmpty {
                    CardRow(title: "Recommended for You", items: home.recommendedItems, shape: .recent) {
                        pageCards(home.recommendedItems)
                    }
                }
                if hasNoRows, home.noticeMessage == nil {
                    MessageView(
                        "Find something to watch",
                        systemImage: "sidebar.left",
                        message: "Choose a library on the left to see everything in it."
                    )
                }
            }
            .padding(.vertical, Style.topSpacing)
        }
    }

    @ViewBuilder
    private func playRow(_ title: String, _ items: [JellyfinItem], isInContinueWatching: Bool = false) -> some View {
        if !items.isEmpty {
            CardRow(title: title, items: items, shape: .wide) {
                ForEach(items) { item in
                    Button {
                        appState.nowPlaying.play(item)
                    } label: {
                        MediaCard(item: item, client: appState.client, shape: .wide, showsProgress: isInContinueWatching)
                    }
                    .cardButton()
                    .modifier(PlayCardMenu(item: item, isInContinueWatching: isInContinueWatching))
                    .accessibilityIdentifier("\(isInContinueWatching ? "continue-watching" : "next-up")-\(item.id)")
                }
            }
        }
    }

    private func pageCards(_ items: [JellyfinItem]) -> some View {
        ForEach(items) { item in
            NavigationLink(value: item) {
                MediaCard(item: item, client: appState.client, shape: .recent)
            }
            .cardButton()
            .itemMenu(item)
            .accessibilityIdentifier("home-\(item.id)")
        }
    }

    private var hasNoRows: Bool {
        let home = appState.home
        return home.resumeItems.isEmpty && home.nextUpItems.isEmpty && home.recentlyAdded.isEmpty && home.recommendedItems.isEmpty
    }

    private func reload() {
        Task { await appState.home.load() }
    }
}

/// These cards play right away, so their menu is the way to the title's page.
private struct PlayCardMenu: ViewModifier {
    @Environment(\.navigationPath) private var path
    let item: JellyfinItem
    let isInContinueWatching: Bool

    func body(content: Content) -> some View {
        content.itemMenu(item, isInContinueWatching: isInContinueWatching) { path?.wrappedValue.append(item) }
    }
}
