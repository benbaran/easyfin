import CinewispCore
import SwiftUI

private enum DetailLibraryFilter: Hashable {
    case genre(String)
    case studio(String)

    var title: String {
        switch self {
        case .genre(let title), .studio(let title): title
        }
    }
}

struct ItemDetailView: View {
    /// The ones that made the title. Some list a dozen that only helped.
    private static let studioCount = 3

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if !os(tvOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
#if os(tvOS)
    /// Whether someone moved past the title to the rows of cards.
    @State private var isBelowTitle = false
#endif
    @State private var model: TitlePageModel

    init(item: JellyfinItem) {
        _model = State(initialValue: TitlePageModel(item: item))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Style.sectionSpacing) {
#if !os(tvOS)
                hero
#endif
                VStack(alignment: .leading, spacing: Style.groupSpacing) {
                    if !showsTitleOnPicture {
                        title
                    }
                    metadata
                    TitleActions(model: model)
                    messages
                    if let overview = model.item.overview, !overview.isEmpty {
                        Text(overview)
                            .frame(maxWidth: Style.overviewWidth, alignment: .leading)
                    }
                    metadataSections
                }
                .padding(.horizontal, Style.margin)
                episodesSection
                if model.seasons.count > 1 || model.episodes.isEmpty {
                    cardRow("Seasons", model.seasons)
                }
                peopleSection
                extrasSection
                if !model.similarItems.isEmpty {
                    CardGrid(title: "You Might Also Like") {
                        ForEach(model.similarItems) { item in
                            NavigationLink(value: item) {
                                MediaCard(item: item, client: appState.client, fillsWidth: true)
                            }
                            .cardButton()
                            .itemMenu(item)
                        }
                    }
                }
            }
            .padding(.bottom)
#if os(tvOS)
            .padding(.top, Style.heroTopSpace)
            .background {
                GeometryReader { page in
                    Color.clear.onChange(of: page.frame(in: .global).minY < -Style.heroTopSpace / 2) { _, isPast in
                        isBelowTitle = isPast
                    }
                }
            }
#endif
        }
#if !os(tvOS)
        .ignoresSafeArea(edges: .top)
        .pictureTitle(model.item.name)
#endif
        .overScene {
#if os(tvOS)
            SceneBackground(item: model.item, client: appState.client, isDimmed: isBelowTitle)
#endif
        }
#if os(tvOS)
        .onPlayPauseCommand(perform: playCommand)
#endif
#if os(macOS)
        // The File menu works on the title that's open.
        .focusedSceneValue(\.title, model.item)
#endif
        .loadsPage { await model.load(appState: appState) }
        .onChange(of: appState.actions.latestChange) { _, change in
            guard let change else { return }
            model.apply(change)
            if model.isShow {
                // Watching an episode changes which one is next.
                Task { await model.load(appState: appState) }
            }
        }
        .navigationDestination(for: DetailLibraryFilter.self) { filter in
            switch filter {
            case .genre(let genre):
                ItemListView(
                    title: genre,
                    initialFilters: LibraryFilters(genre: genre)
                )
            case .studio(let studio):
                ItemListView(
                    title: studio,
                    initialFilters: LibraryFilters(studio: studio)
                )
            }
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let errorMessage = model.errorMessage {
            VStack(alignment: .leading, spacing: Style.spacing) {
                MessageLabel(message: errorMessage)
                Button("Try Again") {
                    Task { await model.load(appState: appState) }
                }
                .quietButton()
            }
        }
    }

#if !os(tvOS)
    private var hero: some View {
        Color.clear
            .heroHeight(horizontalSizeClass == .regular ? 1.6 : 1.2)
            .overlay {
                AuthenticatedArtworkImage(
                    client: appState.client,
                    item: model.item,
                    type: "Backdrop",
                    maxWidth: Style.scenePictureWidth
                )
                // The name below says the same.
                .accessibilityHidden(true)
            }
            .background(Style.artworkBackground)
            .overlay { PictureShade() }
            .clipped()
            .reachesTopOfScreen()
            .continuesBehindSideBar()
            .overlay(alignment: .bottomLeading) {
                if showsTitleOnPicture {
                    title
                        .foregroundStyle(.white)
                        .padding(Style.margin)
                }
            }
    }
#endif

    /// Over the picture, a very large title would run into the Back button.
    private var showsTitleOnPicture: Bool {
#if os(tvOS)
        false
#else
        !dynamicTypeSize.isAccessibilitySize
#endif
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: Style.tightSpacing) {
            TitleLogo(item: model.item, client: appState.client)
            if model.item.type == "Episode", let name = model.item.numberedName {
                Text(name)
                    .font(.headline)
                    .accessibilityLabel(model.item.spokenNumberedName)
            }
        }
    }

    private var metadata: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.spacing))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
        return layout {
            if let productionYear = model.item.productionYear {
                Text(String(productionYear))
            }
            if let officialRating = model.item.officialRating {
                Text(officialRating)
                    .padding(.horizontal, Style.tightSpacing * 2)
                    .padding(.vertical, Style.tightSpacing / 2)
                    .overlay(RoundedRectangle(cornerRadius: Style.tightSpacing).stroke(Style.detail))
            }
            if let duration = model.item.duration {
                Text(duration)
            }
            if let communityRating = model.item.communityRating {
                Label(String(format: "%.1f", communityRating), systemImage: "star.fill")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Style.detail)
        // One sentence, because "PG" and "8.7" mean little on their own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenMetadata)
    }

    private var spokenMetadata: String {
        [
            model.item.productionYear.map(String.init),
            model.item.officialRating.map { "Rated \($0)" },
            model.item.spokenDuration,
            model.item.communityRating.map { String(format: "%.1f out of 10 stars", $0) }
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

#if os(tvOS)
    /// The remote's Play button does the same as this page's. Music that's playing keeps the button for itself.
    private var playCommand: (() -> Void)? {
        guard appState.nowPlaying.minimizedPlayback == nil, let title = model.playableItem, title.isPlayable else { return nil }
        return { appState.nowPlaying.play(title) }
    }
#endif

    @ViewBuilder
    private var metadataSections: some View {
        let filters = (model.item.genres ?? []).map(DetailLibraryFilter.genre)
            + (model.item.studios ?? []).prefix(Self.studioCount).map { .studio($0.name) }
        if !filters.isEmpty {
            let links = ForEach(filters, id: \.self) { filter in
                NavigationLink(value: filter) {
                    Text(filter.title)
                        .font(.subheadline)
                        .frame(minHeight: Style.buttonHeight)
                }
                .quietButton()
            }
#if os(tvOS)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Style.spacing) { links }
            }
            .scrollClipDisabled()
#else
            // All of them in view. Many mice can't scroll sideways either.
            WrappingRow(spacing: Style.spacing) { links }
#endif
        }
    }

    /// The episodes themselves, so nobody has to find them behind the picture of a season.
    @ViewBuilder
    private var episodesSection: some View {
        let others = model.otherEpisodes
        if let season = model.season, !others.isEmpty {
            ScrollViewReader { row in
                // As far apart as the margin, so nothing is left of the one before when a later episode comes first.
                CardRow(items: others, shape: .episode, spacing: max(Style.margin, Style.cardSpacing)) {
                    SectionLink(title: season.name, value: season)
                        .accessibilityIdentifier("season-\(season.id)")
                } cards: {
                    ForEach(others) { episode in
                        NavigationLink(value: episode) {
                            MediaCard(
                                item: episode,
                                client: appState.client,
                                shape: .episode,
                                showsProgress: episode.hasProgress
                            )
                        }
                        .cardButton()
                        .itemMenu(episode)
                        .accessibilityIdentifier("episode-\(episode.id)")
                    }
                }
                .onChange(of: model.nextEpisodeID, initial: true) { _, next in
                    guard let next else { return }
                    row.scrollTo(next, anchor: .topLeading)
                }
            }
        }
    }

    @ViewBuilder
    private var peopleSection: some View {
        if let people = model.item.people, !people.isEmpty {
            CardRow(title: "People", fitsTallestCard: true) {
                ForEach(people.credits.prefix(20)) { person in
                    NavigationLink(value: person) {
                        PersonCard(person: person)
                    }
                    .cardButton(isRound: true)
                    .accessibilityIdentifier("person-\(person.id)")
                }
            }
        }
    }

    @ViewBuilder
    private var extrasSection: some View {
        if !model.extras.isEmpty {
            CardRow(title: "Trailers & Extras", items: model.extras, shape: .wide) {
                ForEach(model.extras) { extra in
                    Button {
                        appState.nowPlaying.play(extra)
                    } label: {
                        MediaCard(item: extra, client: appState.client, shape: .wide)
                    }
                    .cardButton()
                    .accessibilityIdentifier("extra-\(extra.id)")
                }
            }
        }
    }

    @ViewBuilder
    private func cardRow(_ title: String, _ items: [JellyfinItem]) -> some View {
        if !items.isEmpty {
            CardRow(title: title, items: items) {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        MediaCard(item: item, client: appState.client)
                    }
                    .cardButton()
                    .itemMenu(item)
                }
            }
        }
    }
}
