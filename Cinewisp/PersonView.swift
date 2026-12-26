import SwiftUI

/// Everything in the library that someone acted in or helped make.
struct PersonView: View {
    private static let groups: [SearchGroup] = [.movies, .shows, .episodes, .videos]

    @Environment(AppState.self) private var appState
    let person: JellyfinPerson
    @State private var pagers = Dictionary(
        uniqueKeysWithValues: PersonView.groups.map { ($0, ItemPager(startsLoading: true)) }
    )

    var body: some View {
        Group {
            if !groupsWithTitles.isEmpty {
                titles
            } else if pagers.values.contains(where: \.isLoading) {
                LoadingStateView("Loading titles…")
            } else if let errorMessage {
                PrimaryErrorView(title: "Couldn't load these titles", message: errorMessage) {
                    Task { await load() }
                }
            } else {
                ContentUnavailableView("Nothing else here yet", systemImage: "film")
            }
        }
        .screenTitle(person.name ?? "Unknown")
        .task { await load() }
    }

    private var titles: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Style.sectionSpacing) {
                ForEach(groupsWithTitles) { group in
                    if let pager = pagers[group] {
                        CardRow(title: group.title) {
                            ForEach(pager.items) { item in
                                NavigationLink(value: item) {
                                    MediaCard(item: item, client: appState.client)
                                }
                                .cardButton()
                                .itemMenu(item)
                                .accessibilityIdentifier("person-title-\(item.id)")
                                .loadsMore(from: pager, after: item, appState: appState)
                            }
                            PageFooter(pager: pager)
                        }
                        .updates(pager, from: appState.actions)
                    }
                }
            }
            .padding(.vertical)
        }
    }

    private var groupsWithTitles: [SearchGroup] {
        Self.groups.filter { pagers[$0]?.items.isEmpty == false }
    }

    private var errorMessage: String? {
        Self.groups.lazy.compactMap { pagers[$0]?.errorMessage }.first
    }

    private func load() async {
        await withTaskGroup(of: Void.self) { tasks in
            for group in Self.groups {
                guard let pager = pagers[group] else { continue }
                tasks.addTask {
                    await pager.load(appState: appState) { startIndex, limit in
                        if let samples = AppState.samples {
                            return samples.titles(with: person, group: group, startIndex: startIndex, limit: limit)
                        }
                        guard let client = appState.client else { throw CancellationError() }
                        return try await client.itemPage(
                            personID: person.id,
                            itemTypes: group.itemTypes,
                            startIndex: startIndex,
                            limit: limit
                        )
                    }
                }
            }
        }
    }
}
