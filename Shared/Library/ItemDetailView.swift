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
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if !os(tvOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
#if os(tvOS)
    @FocusState private var isPlayActionFocused: Bool
    /// Whether someone moved past the title to the rows of cards.
    @State private var isBelowTitle = false
#endif
    let item: JellyfinItem
    @State private var detailedItem: JellyfinItem?
    @State private var similarItems: [JellyfinItem] = []
    @State private var seasons: [JellyfinItem] = []
    /// The season someone is watching, with its episodes.
    @State private var season: JellyfinItem?
    @State private var episodes: [JellyfinItem] = []
    @State private var extras: [JellyfinItem] = []
    @State private var isUpdatingState = false
    /// The episode a show's Play button starts.
    @State private var episodeToPlay: JellyfinItem?
    @State private var actionError: String?
    /// The copy of this title that plays, or `nil` to choose automatically.
    @State private var copyID: String?
    private let copyStore = VideoCopyStore()
    /// Longer seasons continue on their own page.
    private static let episodeLimit = 100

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
                    primaryActions
                    messages
                    if let overview = displayedItem.overview, !overview.isEmpty {
                        Text(overview)
                            .frame(maxWidth: Style.overviewWidth, alignment: .leading)
                    }
                    metadataSections
                }
                .padding(.horizontal, Style.margin)
                episodesSection
                if seasons.count > 1 || episodes.isEmpty {
                    cardRow("Seasons", seasons)
                }
                peopleSection
                extrasSection
                if !similarItems.isEmpty {
                    CardGrid(title: "You Might Also Like") {
                        ForEach(similarItems) { item in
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
        .pictureTitle(displayedItem.name)
#endif
        .overScene {
#if os(tvOS)
            SceneBackground(item: displayedItem, client: appState.client, isDimmed: isBelowTitle)
#endif
        }
#if os(tvOS)
        .onPlayPauseCommand(perform: playCommand)
#endif
#if os(macOS)
        // The File menu works on the title that's open.
        .focusedSceneValue(\.title, displayedItem)
#endif
        .task {
            await loadDetails()
        }
        .onChange(of: appState.actions.latestChange) { _, change in
            guard let change else { return }
            if change.itemID == displayedItem.id {
                detailedItem = displayedItem.copy(userData: change.userData)
            }
            similarItems = similarItems.applying(change)
            seasons = seasons.applying(change)
            episodes = episodes.applying(change)
            if displayedItem.type == "Series" {
                // Watching an episode changes which one is next.
                Task { await loadDetails() }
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
        if let actionError {
            VStack(alignment: .leading, spacing: Style.spacing) {
                MessageLabel(message: actionError)
                Button("Try Again") {
                    Task { await loadDetails() }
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
                    item: displayedItem,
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
            TitleLogo(item: displayedItem, client: appState.client)
            if displayedItem.type == "Episode", let name = displayedItem.numberedName {
                Text(name)
                    .font(.headline)
            }
        }
    }

    private var metadata: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.spacing))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
        return layout {
            if let productionYear = displayedItem.productionYear {
                Text(String(productionYear))
            }
            if let officialRating = displayedItem.officialRating {
                Text(officialRating)
                    .padding(.horizontal, Style.tightSpacing * 2)
                    .padding(.vertical, Style.tightSpacing / 2)
                    .overlay(RoundedRectangle(cornerRadius: Style.tightSpacing).stroke(Style.detail))
            }
            if let duration = displayedItem.duration {
                Text(duration)
            }
            if let communityRating = displayedItem.communityRating {
                Label(String(format: "%.1f", communityRating), systemImage: "star.fill")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Style.detail)
    }

    /// The title that Play starts: a show's next episode, or this title.
    private var playableItem: JellyfinItem? {
        displayedItem.type == "Series" ? episodeToPlay : displayedItem
    }

#if os(tvOS)
    /// The remote's Play button does the same as this page's. Music that's playing keeps the button for itself.
    private var playCommand: (() -> Void)? {
        guard appState.minimizedPlayback == nil, let playableItem, playableItem.isPlayable else { return nil }
        return { appState.play(playableItem) }
    }
#endif

    private var playTitle: String {
        guard let playableItem else { return "Play" }
        let action = playableItem.hasProgress ? "Resume" : "Play"
        guard displayedItem.type == "Series", let number = playableItem.episodeNumber else { return action }
        return "\(action) \(number)"
    }

    @ViewBuilder
    private var primaryActions: some View {
#if os(tvOS)
        // Close enough for six buttons to fit without wrapping their names.
        HStack(spacing: Style.groupSpacing) {
            playButton
            otherActions
        }
        .focusSection()
#elseif os(macOS)
        // Symbols alone when the window is narrow. Pointing at one shows its name.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Style.spacing) {
                playButton
                otherActions
            }
            .labelStyle(.titleAndIcon)
            .fixedSize()
            HStack(spacing: Style.spacing) {
                playButton
                    .labelStyle(.titleAndIcon)
                otherActions
            }
            .labelStyle(.iconOnly)
        }
#else
        playButton
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Style.spacing))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Style.tightSpacing))
        layout {
            otherActions
        }
        // With very large text, each one is a full-size button that sets its own width.
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? nil : Style.actionWidth)
#endif
    }

    @ViewBuilder
    private var playButton: some View {
        if appState.client != nil, let playableItem {
            Button {
                appState.play(playableItem)
            } label: {
                Label(playTitle, systemImage: "play.fill")
#if os(tvOS)
                    .font(.headline)
                    .frame(minWidth: Style.heroActionWidth, minHeight: Style.buttonHeight)
#else
                    .actionLabel()
#endif
            }
            .prominentButton()
            .accessibilityIdentifier("playButton")
#if os(tvOS)
            .focused($isPlayActionFocused)
            .defaultFocus($isPlayActionFocused, true)
#endif
        }
    }

    @ViewBuilder
    private var otherActions: some View {
        if displayedItem.isPlayable, displayedItem.hasProgress, appState.client != nil {
            Button {
                appState.play(displayedItem, fromBeginning: true)
            } label: {
                TitleActionLabel("Start Over", details: "Start from Beginning", systemImage: "arrow.counterclockwise")
            }
            .titleAction()
            .accessibilityIdentifier("startOverButton")
        }
        Group {
            Button {
                update { try await $0.setPlayed(!isPlayed, for: displayedItem) }
            } label: {
                TitleActionLabel(
                    "Watched",
                    details: isPlayed ? "Mark Unwatched" : "Mark Watched",
                    systemImage: isPlayed ? "checkmark.circle.fill" : "checkmark.circle"
                )
            }
            .titleAction()
            .accessibilityIdentifier("watchedActionButton")

            Button {
                update { try await $0.setFavorite(!isFavorite, for: displayedItem) }
            } label: {
                TitleActionLabel(
                    "Favorite",
                    details: isFavorite ? "Remove Favorite" : "Add to Favorites",
                    systemImage: isFavorite ? "heart.fill" : "heart"
                )
            }
            .titleAction()
            .accessibilityIdentifier("favoriteActionButton")

            if displayedItem.canBeInPlaylist {
                Button {
                    appState.actions.playlistItem = displayedItem
                } label: {
                    TitleActionLabel("Playlist", details: "Add to Playlist", systemImage: "text.badge.plus")
                }
                .titleAction()
                .accessibilityIdentifier("addToPlaylistButton")
            }
        }
        .disabled(isUpdatingState)
#if !os(tvOS)
        if displayedItem.isDownloadable {
            downloadAction
        }
#endif
        versionMenu
    }

#if !os(tvOS)
    @ViewBuilder
    private var downloadAction: some View {
        if let record = appState.downloads.record(for: displayedItem.id) {
            let progress = (record.progress ?? 0).formatted(.percent.precision(.fractionLength(0)))
            let name = switch record.state {
            case .waiting: "Waiting"
            case .downloading: progress
            case .paused: "Paused"
            case .failed: "Try Again"
            case .finished: "On Device"
            }
            Menu {
                DownloadChoices(record: record) { appState.downloads.remove([record]) }
            } label: {
                TitleActionLabel(
                    name,
                    details: record.state == .finished ? "Downloaded" : "Download, \(name)",
                    systemImage: record.state == .finished ? "arrow.down.circle.fill" : "arrow.down.circle.dotted"
                )
            }
            .titleAction()
            .accessibilityIdentifier("downloadButton")
        } else {
            Button {
                Task { await appState.downloads.add([displayedItem]) }
            } label: {
                TitleActionLabel("Download", details: "Download", systemImage: "arrow.down.circle")
            }
            .titleAction()
            .accessibilityIdentifier("downloadButton")
        }
    }
#endif

    /// Only for a title with several copies, so most people never see it.
    @ViewBuilder
    private var versionMenu: some View {
        let choices = VideoCopy.choices(for: displayedItem)
        if !choices.isEmpty, let userID = appState.client?.session.userID {
            let selection = Binding {
                choices.contains { $0.id == copyID } ? copyID : nil
            } set: {
                copyID = $0
                copyStore.choose($0, for: displayedItem.id, userID: userID)
            }
            Menu {
                Picker("Version", selection: selection) {
                    Text("Automatic").tag(String?.none)
                    ForEach(choices) { choice in
                        Text(choice.title).tag(Optional(choice.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                TitleActionLabel(
                    "Version",
                    details: "Version, \(choices.first { $0.id == copyID }?.title ?? "Automatic")",
                    systemImage: "square.stack"
                )
            }
            .titleAction()
            .accessibilityIdentifier("versionButton")
            .task(id: displayedItem.id) {
                copyID = copyStore.copyID(for: displayedItem.id, userID: userID)
            }
        }
    }

    @ViewBuilder
    private var metadataSections: some View {
        let filters = (displayedItem.genres ?? []).map(DetailLibraryFilter.genre)
            + (displayedItem.studios ?? []).map { .studio($0.name) }
        if !filters.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Style.spacing) {
                    ForEach(filters, id: \.self) { filter in
                        NavigationLink(value: filter) {
                            Text(filter.title)
                                .font(.subheadline)
                                .frame(minHeight: Style.buttonHeight)
                        }
                        .quietButton()
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    /// The episodes themselves, so nobody has to find them behind the picture of a season.
    @ViewBuilder
    private var episodesSection: some View {
        let others = episodes.filter { $0.id != displayedItem.id }
        if let season, !others.isEmpty {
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
                .onChange(of: nextEpisodeID, initial: true) { _, next in
                    guard let next else { return }
                    row.scrollTo(next, anchor: .topLeading)
                }
            }
        }
    }

    /// The episode to bring into view: the next one of a show, or the one after this.
    private var nextEpisodeID: String? {
        if displayedItem.type == "Series" { return episodeToPlay?.id }
        guard let index = episodes.firstIndex(where: { $0.id == displayedItem.id }) else { return nil }
        return episodes.dropFirst(index + 1).first?.id ?? episodes.last { $0.id != displayedItem.id }?.id
    }

    @ViewBuilder
    private var peopleSection: some View {
        if let people = displayedItem.people, !people.isEmpty {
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
        if !extras.isEmpty {
            CardRow(title: "Trailers & Extras", items: extras, shape: .wide) {
                ForEach(extras) { extra in
                    Button {
                        appState.play(extra)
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

    private var displayedItem: JellyfinItem {
        detailedItem ?? item
    }

    private var isPlayed: Bool { displayedItem.userData?.played == true }
    private var isFavorite: Bool { displayedItem.userData?.isFavorite == true }

    private func loadDetails() async {
        guard let client = appState.client else { return }
        do {
            if let samples = AppState.samples {
                detailedItem = samples.details(for: item)
                similarItems = samples.similarItems(to: item)
                extras = samples.extras(for: item)
                if item.type == "Series" {
                    seasons = samples.seasons(of: item)
                    episodeToPlay = samples.episodeToPlay(in: item)
                }
            } else {
                async let detail = client.item(id: item.id)
                async let similar = client.similarItems(to: item.id)
                async let extras = client.extras(for: item.id)
                let resolvedItem = try await detail
                detailedItem = resolvedItem
                similarItems = try await similar
                self.extras = await extras
                if resolvedItem.type == "Series" {
                    let found = try await client.seasons(for: resolvedItem.id)
                    seasons = found
                    episodeToPlay = try await client.episodeToPlay(in: resolvedItem, seasons: found)
                } else if let seriesID = resolvedItem.seriesID,
                          resolvedItem.type == "Episode" {
                    seasons = try await client.seasons(for: seriesID)
                }
            }
            actionError = nil
            await loadEpisodes(with: client)
        } catch {
            if let message = appState.presentableMessage(for: error) {
                actionError = message
            }
        }
    }

    /// Without its episodes, a show still lists its seasons.
    private func loadEpisodes(with client: JellyfinClient) async {
        let number = displayedItem.type == "Series" ? episodeToPlay?.parentIndexNumber : displayedItem.parentIndexNumber
        guard let current = seasons.first(where: { $0.indexNumber == number }) ?? seasons.first else { return }
        let page = if let samples = AppState.samples {
            samples.itemPage(parentID: current.id, filters: .defaults, startIndex: 0, limit: Self.episodeLimit)
        } else {
            try? await client.itemPage(parentID: current.id, limit: Self.episodeLimit)
        }
        guard let page, !Task.isCancelled else { return }
        season = current
        episodes = page.items
    }

    private func update(_ action: @escaping @MainActor (ItemActions) async throws -> Void) {
        guard !isUpdatingState else { return }
        isUpdatingState = true
        Task {
            defer { isUpdatingState = false }
            do {
                try await action(appState.actions)
                actionError = nil
            } catch {
                if let message = appState.presentableMessage(for: error) {
                    actionError = message
                }
            }
        }
    }

}

/// A small action under a title's Play button: a symbol with its name below, or side by side where there's room.
private struct TitleActionLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let name: String
    private let details: String
    private let systemImage: String

    /// - Parameter details: What the button does now, for people who hear it instead of seeing its symbol.
    init(_ name: String, details: String, systemImage: String) {
        self.name = name
        self.details = details
        self.systemImage = systemImage
    }

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(details)
    }

    @ViewBuilder
    private var content: some View {
#if os(tvOS)
        Label(name, systemImage: systemImage)
            .font(.headline)
            .lineLimit(1)
            .frame(minHeight: Style.buttonHeight)
#elseif os(macOS)
        Label(name, systemImage: systemImage)
            .frame(minHeight: Style.buttonHeight)
            .help(details)
#else
        if dynamicTypeSize.isAccessibilitySize {
            Label(details, systemImage: systemImage)
                .actionLabel()
        } else {
            VStack(spacing: Style.tightSpacing) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .frame(height: 24)
                Text(name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: Style.iconButtonSize + Style.spacing)
            .contentShape(Rectangle())
        }
#endif
    }
}

private struct TitleActionStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
#if !os(iOS)
        content.quietButton()
#else
        if dynamicTypeSize.isAccessibilitySize {
            content.quietButton()
        } else {
            content.buttonStyle(.plain)
        }
#endif
    }
}

private extension View {
    func titleAction() -> some View {
        modifier(TitleActionStyle())
    }
}
