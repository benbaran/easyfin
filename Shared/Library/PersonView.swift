import CinewispCore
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
                MessageView("Nothing else here yet", systemImage: "film")
            }
        }
        .screenTitle(person.name ?? "Unknown")
        .task { await load() }
    }

    private var titles: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
                ForEach(groupsWithTitles) { group in
                    if let pager = pagers[group] {
                        PagedCardGrid(
                            title: group.title,
                            pager: pager,
                            showsEverything: group == groupsWithTitles.last
                        ) { item in
                            NavigationLink(value: item) {
                                MediaCard(item: item, client: appState.client, fillsWidth: true)
                            }
                            .cardButton()
                            .itemMenu(item)
                            .accessibilityIdentifier("person-title-\(item.id)")
                        }
                    }
                }
            }
            .padding(.top, Style.topSpacing)
            .padding(.bottom)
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
                    await pager.load(appState: appState, cards: .poster) { startIndex, limit in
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

/// Someone's portrait and what they did.
struct PersonCard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let person: JellyfinPerson

    var body: some View {
        VStack(spacing: Style.captionSpacing) {
            AuthenticatedArtworkImage(client: appState.client, item: person.item, maxWidth: Int(Style.portraitSize * 3))
                .frame(width: Style.portraitSize, height: Style.portraitSize)
                .background(Style.artworkBackground)
                .clipShape(Circle())
#if os(tvOS)
                .hoverEffect(.highlight)
#endif
            VStack(spacing: Style.tightSpacing / 2) {
                Text(person.item.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(person.credit)
                    .font(.caption)
                    .foregroundStyle(Style.detail)
            }
            .clearsHighlight()
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        .multilineTextAlignment(.center)
        .frame(width: Style.cardWidth(Style.portraitSize, isLargeText: dynamicTypeSize.isAccessibilitySize))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel([person.item.name, person.credit].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}
