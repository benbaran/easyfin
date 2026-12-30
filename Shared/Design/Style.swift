import CinewispCore
import SwiftUI

/// The one place for sizes and colors, so every screen looks the same. Screens shouldn't choose their own.
enum Style {
    static let tightSpacing: CGFloat = 4
    static let spacing: CGFloat = 12

#if os(tvOS)
    // Apple's guide for Apple TV sets these: 80-point sides, which the system already adds, 40 points between cards,
    // and widths that fit whole cards in a row. A highlighted card grows, so the space around it is wider too.
    static let margin: CGFloat = 0
    /// The part above a page that holds its name and its button.
    static let titleRowHeight: CGFloat = 88
    /// Above the first row of cards, which grow when they're highlighted.
    static let topSpacing: CGFloat = 40
    static let sectionSpacing: CGFloat = 60
    static let headingSpacing: CGFloat = 36
    static let captionSpacing: CGFloat = 20
    /// Moves the name below a highlighted picture out of the way as that grows.
    static let highlightedCaptionShift: CGFloat = 16
    /// Between a name on a picture and the edges, which would otherwise look cramped from the sofa.
    static let labelInset: CGFloat = 24
    /// Between the parts of one group, such as a title's buttons and its description.
    static let groupSpacing: CGFloat = 32
    static let cardSpacing: CGFloat = 40
    /// Between the picture, words, and buttons of a row in a list.
    static let rowSpacing: CGFloat = 24
    static let cornerRadius: CGFloat = 12
    static let wideCardWidth: CGFloat = 410
    static let posterWidth: CGFloat = 260
    static let libraryWidth: CGFloat = 320
    static let thumbnailSize: CGFloat = 80
    static let readableWidth: CGFloat = 760
    static let buttonHeight: CGFloat = 40
    static let iconButtonSize: CGFloat = 66
    static let logoSize: CGFloat = 96
    /// As wide as the fields in a panel.
    static let actionWidth: CGFloat = 696
    static let messageButtonWidth: CGFloat = 400
    static let panelPadding: CGFloat = 32
    static let portraitSize: CGFloat = 217
    static let listWidth: CGFloat = 1_120
    static let queueSpacing: CGFloat = 16
    static let profilePictureSize: CGFloat = 240
    static let albumCoverSize: CGFloat = 240
    static let titleLogoWidth: CGFloat = 640
    static let titleLogoHeight: CGFloat = 200
    static let heroTopSpace: CGFloat = 260
    static let overviewWidth: CGFloat = 1_100
    static let heroActionWidth: CGFloat = 240
    static let scannableSize: CGFloat = 220
    /// Room for the player's own spinner.
    static let playButtonSize: CGFloat = 120
    static let waitWidth: CGFloat = 900
    static let wideWaitWidth: CGFloat = 900
#elseif os(macOS)
    // A Mac's text is smaller, and a pointer needs less room than a finger.
    static let margin: CGFloat = 20
    static let topSpacing: CGFloat = 16
    static let sectionSpacing: CGFloat = 28
    static let headingSpacing: CGFloat = 10
    static let captionSpacing: CGFloat = 6
    static let labelInset: CGFloat = 10
    static let groupSpacing: CGFloat = 14
    static let cardSpacing: CGFloat = 16
    static let rowSpacing: CGFloat = 10
    static let cornerRadius: CGFloat = 8
    static let wideCardWidth: CGFloat = 220
    static let posterWidth: CGFloat = 140
    static let libraryWidth: CGFloat = 200
    static let thumbnailSize: CGFloat = 36
    static let readableWidth: CGFloat = 420
    static let buttonHeight: CGFloat = 18
    static let iconButtonSize: CGFloat = 28
    static let logoSize: CGFloat = 56
    static let actionWidth: CGFloat = 280
    static let messageButtonWidth: CGFloat = 200
    static let panelPadding: CGFloat = 20
    static let portraitSize: CGFloat = 92
    static let listWidth: CGFloat = 760
    static let queueSpacing: CGFloat = 0
    static let profilePictureSize: CGFloat = 96
    static let albumCoverSize: CGFloat = 200
    static let numberWidth: CGFloat = 24
    static let titleLogoWidth: CGFloat = 340
    static let titleLogoHeight: CGFloat = 110
    static let heroHeight: CGFloat = 380
    static let shortestHero: CGFloat = 260
    static let overviewWidth: CGFloat = 700
    static let playButtonSize: CGFloat = 60
    static let waitWidth: CGFloat = 400
    static let wideWaitWidth: CGFloat = 760
    static let previewWidth: CGFloat = 200
    static let playerCenterClearance: CGFloat = 110
    /// A short list or form in a sheet or popover.
    static let popupWidth: CGFloat = 440
    static let popupHeight: CGFloat = 460
    static let shortPopupHeight: CGFloat = 280
    static let volumeWidth: CGFloat = 90
#else
    static let margin: CGFloat = 16
    /// Above the first row. With the space below the buttons there, it's as wide as the margin.
    static let topSpacing: CGFloat = 4
    static let sectionSpacing: CGFloat = 24
    static let headingSpacing: CGFloat = 12
    static let captionSpacing: CGFloat = 6
    static let labelInset: CGFloat = 12
    static let groupSpacing: CGFloat = 16
    static let cardSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 12
    static let cornerRadius: CGFloat = 10
    static let wideCardWidth: CGFloat = 220
    static let posterWidth: CGFloat = 108
    static let libraryWidth: CGFloat = 150
    static let thumbnailSize: CGFloat = 44
    static let readableWidth: CGFloat = 480
    /// With the padding a button adds, this makes a 44-point target.
    static let buttonHeight: CGFloat = 32
    static let iconButtonSize: CGFloat = 44
    static let logoSize: CGFloat = 56
    static let actionWidth: CGFloat = 448
    static let messageButtonWidth: CGFloat = 240
    static let panelPadding: CGFloat = 16
    static let portraitSize: CGFloat = 92
    /// Rows stretched across an iPad are hard to follow from one side to the other.
    static let listWidth: CGFloat = 700
    /// An iPad has room for larger pictures.
    static let roomyCardScale: CGFloat = 1.25
    static let queueSpacing: CGFloat = 0
    static let profilePictureSize: CGFloat = 112
    static let titleLogoWidth: CGFloat = 280
    static let titleLogoHeight: CGFloat = 96
    static let heroHeight: CGFloat = 300
    /// Enough for the words and the button on the picture.
    static let shortestHero: CGFloat = 260
    static let overviewWidth: CGFloat = 700
    static let playButtonSize: CGFloat = 72
    static let albumCoverSize: CGFloat = 200
    /// Room for two digits, so the names of songs line up.
    static let numberWidth: CGFloat = 24
    /// Short lines are easier to read at a glance.
    static let waitWidth: CGFloat = 400
    static let wideWaitWidth: CGFloat = 760
    static let previewWidth: CGFloat = 176
    /// Lifts a message above the play button.
    static let playerCenterClearance: CGFloat = 140
#endif

    /// Playlists can hold movies, shows, and music, so their symbol doesn't favor one.
    static let playlistSymbol = "list.and.film"

    /// Black, or white in dark mode, so the color on a screen comes from its pictures.
    static let accent = Color.primary

    /// Words on a button filled with the accent color.
#if os(macOS)
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .black : .white
    })
#else
    static let onAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : .white
    })
#endif

    /// For less important text. The system's secondary color is too faint for small text.
    static let detail = Color.primary.opacity(0.7)

#if os(iOS)
    /// Behind every page, and behind every row or group on one.
    static let page = Color(.systemBackground)
    static let row = Color(.secondarySystemBackground)
#elseif os(macOS)
    static let page = Color(nsColor: .windowBackgroundColor)
    static let row = Color(nsColor: .controlBackgroundColor)
#endif

    static let artworkBackground = LinearGradient(
        colors: [Color(white: 0.36), Color(white: 0.12)],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Very large text needs a wider card to stay readable.
    static func cardWidth(_ width: CGFloat, isLargeText: Bool) -> CGFloat {
        isLargeText ? width * 1.5 : width
    }

    /// Wide enough to stay sharp, and the same everywhere, so a picture that's already saved can be used again.
    static let posterPictureWidth = 600
    static let logoPictureWidth = 800
#if os(tvOS)
    static let scenePictureWidth = 1_920
#else
    static let scenePictureWidth = 1_600
#endif

    @MainActor
    static func pictureWidth(for cardWidth: CGFloat) -> Int {
#if os(iOS)
        Int(cardWidth * (UIDevice.current.userInterfaceIdiom == .pad ? roomyCardScale : 1) * 3)
#else
        Int(cardWidth * 3)
#endif
    }
}

/// The heading above a row or a group.
struct SectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
#if os(tvOS)
            .font(.headline)
#else
            .font(.title3.bold())
#endif
            .accessibilityAddTraits(.isHeader)
    }
}

/// A heading that opens everything in its row.
struct SectionLink<Value: Hashable>: View {
    let title: String
    let value: Value

    var body: some View {
        NavigationLink(value: value) {
            HStack(spacing: Style.tightSpacing * 2) {
                SectionTitle(title)
                Image(systemName: "chevron.forward")
                    .font(.subheadline.bold())
                    .foregroundStyle(Style.detail)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .tapTarget()
        }
        .buttonStyle(.plain)
#if os(iOS)
        // The larger tap area shouldn't push the row down.
        .padding(.vertical, -Style.spacing)
#endif
        .accessibilityHint("Shows everything")
    }
}

/// A heading with a row of cards that scrolls sideways.
struct CardRow<Heading: View, Cards: View>: View {
    /// A short row that measures every card, so it's exactly as tall as its longest name needs.
    var fitsTallestCard = false
    /// The titles in a longer row, which only creates the cards on the screen. It makes room for the longest of their names.
    var items: [JellyfinItem] = []
    var shape = MediaCard.Shape.poster
    var spacing = Style.cardSpacing
    @ViewBuilder let heading: Heading
    @ViewBuilder let cards: Cards

    var body: some View {
        VStack(alignment: .leading, spacing: Style.headingSpacing) {
            heading
                .padding(.horizontal, Style.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                Group {
                    if fitsTallestCard {
                        HStack(alignment: .top, spacing: spacing) { cards }
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            LazyHStack(alignment: .top, spacing: spacing) { cards }
                            tallestCard
                        }
                    }
                }
            }
            // A margin instead of padding, so a card that's scrolled into view lines up with the heading.
            .contentMargins(.horizontal, Style.margin, for: .scrollContent)
            // Lets the highlighted card grow past the edge of its row.
            .scrollClipDisabled()
#if os(macOS)
            .sidewaysArrows()
#endif
        }
#if os(tvOS)
        .focusSection()
#endif
    }

    /// Every card on top of each other, invisible and without its picture.
    private var tallestCard: some View {
        ZStack(alignment: .top) {
            ForEach(items) { MediaCard(item: $0, client: nil, shape: shape, isMeasuring: true) }
        }
        .fixedSize()
        .frame(width: 0)
        .hidden()
    }
}

extension CardRow where Heading == SectionTitle {
    init(
        title: String,
        fitsTallestCard: Bool = false,
        items: [JellyfinItem] = [],
        shape: MediaCard.Shape = .poster,
        @ViewBuilder cards: () -> Cards
    ) {
        self.init(
            fitsTallestCard: fitsTallestCard, items: items, shape: shape, heading: { SectionTitle(title) }, cards: cards
        )
    }
}

/// Cards in as many columns as fit.
struct CardColumns<Cards: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    var width = Style.posterWidth
    var spacing = Style.sectionSpacing
    @ViewBuilder let cards: Cards

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: Style.cardSpacing, alignment: .top)],
            alignment: .leading,
            spacing: spacing
        ) {
            cards
        }
    }

    private var minimumWidth: CGFloat {
        let width = Style.cardWidth(width, isLargeText: dynamicTypeSize.isAccessibilitySize)
#if os(iOS)
        return horizontalSizeClass == .regular ? width * Style.roomyCardScale : width
#else
        return width
#endif
    }
}

/// A heading with cards in as many columns as fit, for screens with room to show several rows at once.
struct CardGrid<Cards: View>: View {
    let title: String
    @ViewBuilder let cards: Cards

    var body: some View {
        VStack(alignment: .leading, spacing: Style.headingSpacing) {
            SectionTitle(title)
            CardColumns { cards }
        }
        .padding(.horizontal, Style.margin)
#if os(tvOS)
        .focusSection()
#endif
    }
}

/// A grid that starts with a few rows when others follow it, so a long one can't hide them.
struct PagedCardGrid<Card: View>: View {
    @Environment(AppState.self) private var appState
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    let title: String
    let pager: ItemPager
    /// True when nothing follows this grid.
    var showsEverything = false
    @ViewBuilder let card: (JellyfinItem) -> Card
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Style.spacing) {
            CardGrid(title: title) {
                ForEach(shownItems) { item in
                    card(item)
                        .onAppear {
                            guard isComplete, pager.pages.shouldLoadMore(whenShowing: item) else { return }
                            Task { await pager.loadMore(appState: appState) }
                        }
                }
            }
            if isComplete {
                PageFooter(pager: pager)
            } else {
                Button {
                    isExpanded = true
                } label: {
                    Text("Show All \(title)")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Style.buttonHeight)
                }
                .quietButton()
                .padding(.horizontal, Style.margin)
                .accessibilityIdentifier("show-all-\(title)")
            }
        }
        .updates(pager, from: appState.actions)
    }

    private var isComplete: Bool {
        showsEverything || isExpanded || pager.items.count <= previewCount
    }

    private var shownItems: [JellyfinItem] {
        isComplete ? pager.items : Array(pager.items.prefix(previewCount))
    }

    /// About two rows.
    private var previewCount: Int {
#if os(iOS)
        horizontalSizeClass == .regular ? 14 : 6
#else
        12
#endif
    }
}

/// A title's picture, name, and one line of details. Used wherever a title appears as a card.
struct MediaCard: View {
    enum Shape {
        /// A wide picture, for titles that start playing. Every other card opens a page.
        case wide
        /// A tall poster.
        case poster
        /// A poster for something new. New episodes show their show's poster.
        case recent
        /// A wide picture with the episode's number, for a season.
        case episode
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    let item: JellyfinItem
    let client: JellyfinClient?
    var shape = Shape.poster
    var showsProgress = false
    /// Grids choose the width themselves.
    var fillsWidth = false
    /// While choosing titles for a playlist: whether this one is already in it.
    var addedState: Bool?
    /// Takes the same room without loading a picture.
    var isMeasuring = false

    var body: some View {
        VStack(alignment: .leading, spacing: Style.captionSpacing) {
            artwork
                // However many lines very large words need, the picture keeps its size.
                .layoutPriority(1)
            caption
                .clearsHighlight()
        }
        .multilineTextAlignment(.leading)
        .frame(width: fillsWidth ? nil : cardWidth, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: Style.tightSpacing) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            // An empty line keeps every card in a grid the same height.
            Text(details.isEmpty ? " " : details)
                .font(.caption)
                .foregroundStyle(Style.detail)
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        // A row that only creates the cards on the screen can offer less height than the name needs.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var artwork: some View {
        Color.clear
            .aspectRatio(pictureShape, contentMode: .fit)
            .overlay {
                if !isMeasuring {
                    picture
                }
            }
            .background(Style.artworkBackground)
            .overlay(alignment: .bottomTrailing) {
                if shape == .wide, item.isPlayable {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.5))
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let addedState {
                    Image(systemName: addedState ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, addedState ? .green : .black.opacity(0.6))
                        .padding(6)
                } else {
                    marks
                }
            }
            .overlay(alignment: .bottom) {
                if showsProgress {
                    WatchedBar(item: item)
                        .padding(Style.tightSpacing * 2)
                        // Leaves room for the play symbol.
                        .padding(.trailing, Style.iconButtonSize * 0.75)
                }
            }
            .clipShape(outline)
            .pictureEdge(outline)
#if os(tvOS)
            .hoverEffect(.highlight)
#endif
    }

    private var picture: some View {
        AuthenticatedArtworkImage(
            client: client,
            item: shape.pictured(item),
            type: shape.pictureType,
            maxWidth: shape.pictureWidth,
            // Album covers are cropped here like everywhere else.
            contentMode: isWide || pictureShape == 1 ? .fill : .fit(pictureShape)
        )
    }

    @ViewBuilder
    private var marks: some View {
        let isFavorite = item.userData?.isFavorite == true
        let isWatched = item.userData?.played == true
        if !isWide || shape == .episode, isFavorite || isWatched {
            HStack(spacing: Style.tightSpacing) {
                if isFavorite {
                    Image(systemName: "heart.fill")
                }
                if isWatched {
                    Image(systemName: "checkmark.circle.fill")
                }
            }
            .font(.caption)
            .foregroundStyle(.white)
            .padding(6)
            .background(.black.opacity(0.6), in: Capsule())
            .padding(6)
        }
    }

    private var pictureShape: CGFloat {
        if isWide { return 16 / 9 }
        // Album covers are square.
        return ["MusicAlbum", "MusicArtist", "Audio"].contains(item.type) ? 1 : 2 / 3
    }

    /// People are round everywhere, so an artist looks different from an album.
    private var outline: AnyShape {
        item.type == "MusicArtist" ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
    }

    private var isWide: Bool { shape.isWide }

    private var cardWidth: CGFloat {
        let widths: [Shape: CGFloat] = [.wide: Style.wideCardWidth, .episode: Style.wideCardWidth]
        let width = Style.cardWidth(
            widths[shape] ?? Style.posterWidth,
            isLargeText: dynamicTypeSize.isAccessibilitySize
        )
#if os(iOS)
        return horizontalSizeClass == .regular ? width * Style.roomyCardScale : width
#else
        return width
#endif
    }

    /// A new episode is easier to recognize by its show.
    private var name: String {
        if shape == .episode { return item.nameInSeason }
        return shape == .recent && item.type == "Episode" ? item.seriesName ?? item.name : item.name
    }

    private var detailParts: [String] {
        // An artist's year and length say nothing useful.
        if item.type == "MusicArtist" { return [] }
        if item.type == "MusicAlbum", let artists = item.artists, !artists.isEmpty { return [artists.joined(separator: ", ")] }
        if shape == .episode { return [showsProgress ? item.remainingDuration : item.duration].compactMap { $0 } }
        if shape == .recent, item.type == "Episode" { return [item.numberedName].compactMap { $0 } }
        let duration = showsProgress ? item.remainingDuration : item.duration
        let first = shape == .wide ? item.episodeLabel ?? item.extraLabel : item.productionYear.map(String.init)
        return [first, duration].compactMap { $0 }
    }

    private var details: String { detailParts.joined(separator: " · ") }

    private var accessibilitySummary: String {
        ([name] + detailParts).joined(separator: ", ")
    }
}

/// A library, with its name over a scene from the newest title in it.
struct LibraryCard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    let library: JellyfinItem
    /// Grids choose the width themselves.
    var fillsWidth = false

    var body: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let newest = appState.home.newestItem(in: library) {
                    AuthenticatedArtworkImage(
                        client: appState.client,
                        item: newest,
                        type: PicturePreparer.libraryPictureType,
                        maxWidth: PicturePreparer.libraryPictureWidth
                    )
                } else {
                    Image(systemName: library.placeholderSymbol)
                        .font(.title)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .background(Style.artworkBackground)
            .overlay { PictureShade() }
            .overlay(alignment: .bottomLeading) {
                Text(library.name)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.leading)
                    .padding(Style.labelInset)
            }
            .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
#if os(tvOS)
            .hoverEffect(.highlight)
#endif
            .frame(width: fillsWidth ? nil : cardWidth)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(library.name)
    }

    private var cardWidth: CGFloat {
        let width = Style.cardWidth(Style.libraryWidth, isLargeText: dynamicTypeSize.isAccessibilitySize)
#if os(iOS)
        return horizontalSizeClass == .regular ? width * Style.roomyCardScale : width
#else
        return width
#endif
    }
}

/// A list in the colors of every other page. The system's own would turn the page gray and the rows white.
struct PageList<Rows: View>: View {
    /// On a Mac, movies and songs fill the page, while choices look like the ones in System Settings.
    var showsTitles = false
    @ViewBuilder let rows: Rows

    var body: some View {
#if os(tvOS)
        List { rows }
#elseif os(macOS)
        if showsTitles {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Style.tightSpacing) { rows }
                    .buttonStyle(RowButtonStyle())
                    .padding(.horizontal, Style.margin)
                    .padding(.vertical, Style.topSpacing)
            }
        } else {
            Form {
                Group { rows }
                    .buttonStyle(RowButtonStyle())
            }
            .formStyle(.grouped)
        }
#else
        List {
            Group { rows }
                .listRowBackground(Style.row)
                // On a Mac, icons in a list ignore the app's color and turn blue.
                .listItemTint(Style.accent)
        }
        .scrollContentBackground(.hidden)
#endif
    }
}

#if os(macOS)
private struct ShortPopupKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct PopupSize: ViewModifier {
    @State private var isShort = false

    func body(content: Content) -> some View {
        content
            .frame(minWidth: Style.popupWidth, minHeight: isShort ? Style.shortPopupHeight : Style.popupHeight)
            .onPreferenceChange(ShortPopupKey.self) { [$isShort] in $isShort.wrappedValue = $0 }
    }
}

/// A row that does something, highlighted under the pointer. A Mac would draw a small button inside the row.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        @Environment(\.isEnabled) private var isEnabled
        @State private var isPointedAt = false
        let configuration: Configuration

        var body: some View {
            configuration.label
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, minHeight: Style.buttonHeight, alignment: .leading)
                .contentShape(Rectangle())
                .background {
                    RoundedRectangle(cornerRadius: Style.cornerRadius / 2)
                        .fill(.quaternary)
                        .opacity(isEnabled && (isPointedAt || configuration.isPressed) ? 1 : 0)
                        .padding(.horizontal, -Style.tightSpacing)
                }
                .onHover { isPointedAt = $0 }
        }

        private var foreground: Color {
            if !isEnabled { return Style.detail }
            return configuration.role == .destructive ? .red : .primary
        }
    }
}
#endif

extension Section where Parent == ListHeading, Content: View, Footer == EmptyView {
    /// A group in a list, with a heading that's easy to read.
    init(titled title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            ListHeading(title: title)
        }
    }
}

/// The heading above a group in a list.
struct ListHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .foregroundStyle(Style.detail)
#if os(tvOS)
            .font(.callout)
            .padding(.top, Style.groupSpacing)
            .padding(.bottom, Style.tightSpacing * 2)
#endif
    }
}

/// How far someone got, along the bottom of a picture.
struct WatchedBar: View {
    let item: JellyfinItem

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(.white.opacity(0.35))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: geometry.size.width * progress)
                }
        }
        .frame(height: Style.tightSpacing)
        // Keeps both parts visible on a white picture.
        .padding(Style.tightSpacing / 2)
        .background(.black.opacity(0.55), in: Capsule())
        .accessibilityHidden(true)
    }

    private var progress: CGFloat {
        CGFloat(min(max(item.userData?.playedPercentage ?? 0, 0), 100) / 100)
    }
}

/// A message in the middle of an otherwise empty screen, with what someone can do about it.
struct MessageView<Actions: View>: View {
    private let title: String
    private let systemImage: String
    private let message: String?
    private let actions: Actions

    init(_ title: String, systemImage: String, message: String? = nil, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message {
                Text(message)
                    .foregroundStyle(Style.detail)
            }
        } actions: {
            VStack(spacing: Style.rowSpacing) {
                actions
            }
            // Buttons below each other are all as wide.
            .frame(idealWidth: Style.messageButtonWidth)
            .padding(.top, Style.tightSpacing)
        }
        .centeredMessage()
    }
}

/// The app's mark on the screens that introduce it.
struct AppMark: View {
    var body: some View {
        Image(systemName: "play.circle.fill")
            .font(.system(size: Style.logoSize))
            .foregroundStyle(Style.accent)
            .accessibilityHidden(true)
    }
}

/// The main button below the fields of a form.
struct FormButton: View {
    let title: String
    let isWorking: Bool
    let action: () -> Void

    init(_ title: String, isWorking: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isWorking = isWorking
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            if isWorking {
                ProgressView().actionLabel(fillsRow: true)
            } else {
                Text(title).actionLabel(fillsRow: true)
            }
        }
#if !os(tvOS)
        .prominentButton()
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
#endif
    }
}

/// Something to do with a whole list.
struct ListAction: Identifiable {
    let title: String
    let systemImage: String
    let id: String
    let perform: () -> Void

    init(_ title: String, systemImage: String, identifier: String, perform: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        id = identifier
        self.perform = perform
    }
}

#if !os(tvOS)
private struct ButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Style.tightSpacing * 2) {
            configuration.icon
            configuration.title
        }
    }
}
#endif

/// The buttons above a list, with the main one first. Apple TV shows them as rows, which are easier to reach there.
struct ListActions: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let actions: [ListAction]

    var body: some View {
#if os(macOS)
        HStack(spacing: Style.rowSpacing) { buttons }
            .padding(.vertical, Style.tightSpacing)
#else
        rows
#endif
    }

#if !os(macOS)
    private var rows: some View {
        Section {
#if os(tvOS)
            ForEach(actions) { action in
                Button(action: action.perform) {
                    Label(action.title, systemImage: action.systemImage)
                }
                .accessibilityIdentifier(action.id)
            }
#else
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Style.rowSpacing))
                : AnyLayout(HStackLayout(spacing: Style.rowSpacing))
            layout { buttons }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
#endif
        }
    }
#endif

#if !os(tvOS)
    private var buttons: some View {
        ForEach(actions) { action in
            if action.id == actions.first?.id {
                button(action).prominentButton()
            } else {
                button(action).quietButton()
            }
        }
    }

    private func button(_ action: ListAction) -> some View {
        Button(action: action.perform) {
            Label(action.title, systemImage: action.systemImage)
                // A list would leave more room after the symbol than other buttons do.
                .labelStyle(ButtonLabelStyle())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
#if os(macOS)
                .actionLabel()
#else
                .actionLabel(fillsRow: true)
#endif
        }
        .accessibilityIdentifier(action.id)
    }
#endif
}

/// A row with a symbol, a name, and more about it below.
struct DetailedLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // A list would wrap very large words around the symbol and cut off the second line.
            HStack(alignment: .firstTextBaseline, spacing: Style.spacing) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                words
            }
        } else {
            Label { words } icon: { Image(systemName: systemImage) }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .foregroundStyle(.primary)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Style.detail)
                // The names of subtitles can be very long.
                .lineLimit(2)
        }
        // A button would otherwise center them.
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A short note about something that went wrong, without taking over the screen.
struct MessageLabel: View {
    let message: String

    var body: some View {
        Label {
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
        }
        .font(.subheadline)
    }
}

#if os(iOS)
private struct ProfileButton: ViewModifier {
    @State private var isShowingProfile = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isShowingProfile = true
                    } label: {
                        Label("Profile", systemImage: "person.crop.circle")
                    }
                    .accessibilityIdentifier("profileButton")
                }
            }
            .popup(isPresented: $isShowingProfile) {
                AccountView()
            }
    }
}
#endif

#if !os(tvOS)
/// A style instead of a modifier, so it knows about a button that's turned off before it gets its style too.
private struct ProminentButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ProminentButton(configuration: configuration)
    }

    private struct ProminentButton: View {
        @Environment(\.isEnabled) private var isEnabled
#if os(macOS)
        @Environment(\.appearsActive) private var appearsActive
#endif
        let configuration: Configuration

        var body: some View {
#if os(macOS)
            // A Mac only takes the color of the words from the words themselves, and grays the button in a window
            // that's behind another one.
            Button(role: configuration.role, action: configuration.trigger) {
                configuration.label
                    .foregroundStyle(!isEnabled ? Style.detail : appearsActive ? Style.onAccent : .primary)
            }
            .buttonStyle(.borderedProminent)
            .tint(Style.accent)
            .controlSize(.large)
#else
            Button(configuration)
                .buttonStyle(.borderedProminent)
                .tint(Style.accent)
                // White words would disappear on the pale button that can't be used yet.
                .foregroundStyle(isEnabled ? Style.onAccent : Style.detail)
#endif
        }
    }
}
#endif

#if os(iOS)
/// Where the large picture at the start of a page is, so the top of the screen can match what's behind it.
@MainActor
@Observable
final class TopOfPage {
    enum Position {
        /// Nothing has moved, and the picture brings its own shade.
        case atRest
        case behindBar
        case scrolledAway
    }

    fileprivate(set) var position = Position.atRest
    /// How far down the time and the buttons reach.
    fileprivate(set) var barHeight: CGFloat = 0
}

private struct TopPicture: ViewModifier {
    /// Far enough for the words on a picture to stay clear of the time.
    private nonisolated static let scrollLimit: CGFloat = 40
    private static let shadeHeight: CGFloat = 140

    @Environment(TopOfPage.self) private var top: TopOfPage?
    @State private var isBesideSidebar = false

    func body(content: Content) -> some View {
        let barHeight = top?.barHeight ?? 0
        content
            .overlay(alignment: .top) {
                if needsShade {
                    LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.shadeHeight)
                        .allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minX > 0 } action: { isBesideSidebar = $0 }
            .onGeometryChange(for: TopOfPage.Position.self) { picture in
                let frame = picture.frame(in: .global)
                if frame.maxY < barHeight { return .scrolledAway }
                return frame.minY > -Self.scrollLimit ? .atRest : .behindBar
            } action: { top?.position = $0 }
    }

    /// Dark enough for the system to show the time in white, whatever the picture. Next to a sidebar, the time isn't
    /// on the picture. Older systems have the frosted strip instead.
    private var needsShade: Bool {
        if #available(iOS 26.0, *) { return !isBesideSidebar }
        return false
    }
}

/// Fades from the page's color, so whatever scrolls up is gone before it reaches the time and the buttons.
private struct BarShade: View {
    var color = Style.page
    /// The part from the top that nothing shows through.
    var solidPart: CGFloat = 0.75

    var body: some View {
        LinearGradient(
            stops: [.init(color: color, location: solidPart), .init(color: color.opacity(0), location: 1)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Keeps the name and the buttons at the top readable while pictures and rows move past them.
private struct ClearTopBar: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { page in
                    let height = page.safeAreaInsets.top
                    BarShade()
                        // Ends above the first row, so it doesn't show until something moves.
                        .frame(height: height)
                        .offset(y: -height)
                }
                .ignoresSafeArea(edges: .horizontal)
                .opacity(isOn ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .background(Style.page)
    }
}

/// Fades a page that starts with a large picture behind the time and the buttons, and shows its name between them
/// once the picture is gone.
private struct TopFade: ViewModifier {
    let title: String?
    @State private var top = TopOfPage()

    func body(content: Content) -> some View {
        content
            .environment(top)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top.barHeight = $0 }
            .overlay {
                GeometryReader { page in
                    let height = page.safeAreaInsets.top
                    ZStack {
                        BarShade(color: .black.opacity(0.7), solidPart: 0.4)
                            .opacity(top.position == .behindBar ? 1 : 0)
                        BarShade()
                            .opacity(showsTitle ? 1 : 0)
                    }
                    .frame(height: height + Style.sectionSpacing)
                    .offset(y: -height)
                }
                .ignoresSafeArea(edges: .horizontal)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .toolbar {
                if let title {
                    ToolbarItem(placement: .principal) {
                        // Without anything here, the system would show the name all the time.
                        ZStack {
                            Color.clear.accessibilityHidden(true)
                            if showsTitle {
                                Text(title)
                                    .font(.headline)
                                    .lineLimit(1)
                                    .transition(.opacity)
                                    .accessibilityIdentifier("name-at-top")
                            }
                        }
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: top.position)
    }

    private var showsTitle: Bool { top.position == .scrolledAway }
}

/// Newer systems fade every page by themselves.
private struct StatusBarShade: ViewModifier {
    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { screen in
                    let height = screen.safeAreaInsets.top
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .mask {
                            LinearGradient(
                                stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .frame(height: height)
                        .offset(y: -height)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}
#endif

#if os(iOS)
private struct ReadableRows: ViewModifier {
    @State private var room = Room()

    /// What the list can use, next to a sidebar if there is one.
    private struct Room: Equatable {
        var width: CGFloat = 0
        var leadingInset: CGFloat = 0
        var trailingInset: CGFloat = 0
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Room.self) {
                Room(width: $0.size.width, leadingInset: $0.safeAreaInsets.leading, trailingInset: $0.safeAreaInsets.trailing)
            } action: { room = $0 }
            // Margins count from the edge of the screen, so they include the part under a sidebar.
            .contentMargins(.leading, margin(besides: room.leadingInset), for: .scrollContent)
            .contentMargins(.trailing, margin(besides: room.trailingInset), for: .scrollContent)
    }

    /// The system's own margins are right for anything narrower.
    private func margin(besides inset: CGFloat) -> CGFloat? {
        room.width > Style.listWidth ? inset + (room.width - Style.listWidth) / 2 : nil
    }
}
#endif

#if os(tvOS)
/// Tells a page that its rows sit in the middle of the screen.
private struct CenteredRowsKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The system's own title is too faint to read on Apple TV, and stays in place while covers move past it.
/// This one lines up with what's below it: covers start on the left, and lists sit in the middle.
private struct TVScreenTitle<Button: View>: ViewModifier {
    let title: String
    let showsButton: Bool
    let button: Button
    @State private var isScrolled = false
    @State private var hasCenteredRows = false

    func body(content: Content) -> some View {
        trackingScroll(content)
            .onPreferenceChange(CenteredRowsKey.self) { hasCenteredRows = $0 }
            .overlay {
                // The system makes a name on the left of its own bar look like a button, and menus there don't open.
                GeometryReader { page in
                    ZStack {
                        name
                            .frame(maxWidth: .infinity, alignment: hasCenteredRows ? .center : .leading)
                        if showsButton, !isScrolled {
                            button
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .frame(width: page.size.width, height: Style.titleRowHeight)
                    // Reaches the button from any cover below it.
                    .focusSection()
                    .offset(y: -Style.titleRowHeight)
                }
            }
            .toolbar {
                // Keeps the room for the name.
                ToolbarItem(placement: .principal) { name.hidden() }
            }
            .animation(.default, value: isScrolled)
    }

    private var name: some View {
        Text(title)
            .font(.title3.bold())
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
            .opacity(isScrolled ? 0 : 1)
    }

    @ViewBuilder
    private func trackingScroll(_ content: Content) -> some View {
        if #available(tvOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > Style.sectionSpacing
            } action: { _, isScrolled in
                self.isScrolled = isScrolled
            }
        } else {
            content
        }
    }
}

private struct HighlightClearance: ViewModifier {
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .offset(y: isFocused ? Style.highlightedCaptionShift : 0)
            .animation(.easeOut(duration: 0.2), value: isFocused)
    }
}

private struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Style.rowSpacing) {
            configuration.icon
                .foregroundStyle(.primary)
                .frame(width: Style.thumbnailSize)
            configuration.title
        }
    }
}
#endif

#if os(macOS)
/// Arrows at both ends of a row while the pointer is on it. Many mice can't scroll sideways.
private struct SidewaysArrows: ViewModifier {
    private struct Reach: Equatable {
        var offset: CGFloat = 0
        var width: CGFloat = 0
        var end: CGFloat = 0
    }

    @State private var position = ScrollPosition(edge: .leading)
    @State private var reach = Reach()
    @State private var isPointedAt = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Reach.self) { geometry in
                Reach(
                    offset: geometry.contentOffset.x + geometry.contentInsets.leading,
                    width: geometry.containerSize.width,
                    // The container's width already leaves out the margins.
                    end: geometry.contentSize.width - geometry.containerSize.width
                )
            } action: { _, new in reach = new }
            .overlay(alignment: .leading) {
                if isPointedAt, reach.offset > 1 {
                    arrow("Previous", systemImage: "chevron.backward", by: -1)
                }
            }
            .overlay(alignment: .trailing) {
                if isPointedAt, reach.offset < reach.end - 1 {
                    arrow("Next", systemImage: "chevron.forward", by: 1)
                }
            }
            .onHover { isPointedAt = $0 }
    }

    private func arrow(_ title: String, systemImage: String, by direction: CGFloat) -> some View {
        Button {
            // A part of what's visible stays, so nobody loses their place.
            let target = min(max(reach.offset + direction * reach.width * 0.8, 0), reach.end)
            withAnimation { position.scrollTo(x: target) }
        } label: {
            Label(title, systemImage: systemImage)
                .floatingControl()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Style.tightSpacing)
    }
}

extension View {
    fileprivate func sidewaysArrows() -> some View {
        modifier(SidewaysArrows())
    }
}
#endif

extension Optional where Wrapped == ButtonRole {
    /// Removes something from a row in a list. Red is too faint on Apple TV's white highlighted row.
    static var removalRow: ButtonRole? {
#if os(tvOS)
        nil
#else
        .destructive
#endif
    }
}

/// Shows a popup while there's a value for it.
@MainActor
func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}

extension View {
    /// Continues a large picture behind the bar at the side of a folding iPhone, instead of leaving a white strip.
    @ViewBuilder
    func continuesBehindSideBar() -> some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, macOS 26.0, *) {
            backgroundExtensionEffect()
        } else {
            self
        }
#else
        self
#endif
    }

    /// Something to choose or read before going back to this screen. Apple TV would squeeze a sheet into a small box,
    /// so it uses the whole screen there.
    func popup(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
#if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            content().opaqueScreen()
        }
#elseif os(macOS)
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().popupSize() }
#else
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().fadesAtTop() }
#endif
    }

    /// Apple TV would otherwise show the screen behind through this one.
    @ViewBuilder
    func opaqueScreen() -> some View {
#if os(tvOS)
        presentationBackground(.ultraThickMaterial)
#else
        self
#endif
    }

    func popup<Item: Identifiable>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> some View) -> some View {
#if os(tvOS)
        fullScreenCover(item: item) {
            content($0).opaqueScreen()
        }
#elseif os(macOS)
        sheet(item: item) { content($0).popupSize() }
#else
        sheet(item: item) { content($0).fadesAtTop() }
#endif
    }

#if os(iOS)
    /// What scrolls up fades below the title. The other choice of the system is a hard line across posters and names.
    /// Popups need their own, because they don't take over the choice of the screen behind.
    @ViewBuilder
    func fadesAtTop() -> some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
#else
        self
#endif
    }
#endif

#if os(macOS)
    /// Sheets on a Mac are only as large as what's in them, and a list has no size of its own.
    func popupSize() -> some View {
        modifier(PopupSize())
    }
#endif

    /// Pictures and lists fade out below the time, the battery, and the Dynamic Island instead of running into them.
    /// Belongs on the outermost view, where the safe area is only what the device itself takes.
    @ViewBuilder
    func keepsStatusBarClear() -> some View {
#if os(iOS)
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            fadesAtTop()
        } else {
            modifier(StatusBarShade())
        }
#else
        modifier(StatusBarShade())
#endif
#else
        self
#endif
    }

#if os(iOS)
    /// Belongs on a page that starts with a large picture behind the buttons at the top.
    func fadesBehindTopBar() -> some View {
        modifier(TopFade(title: nil))
    }

    /// Names a page that starts with a large picture. The name shows once the picture is gone.
    func pictureTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .modifier(TopFade(title: title))
    }
#endif

#if os(macOS)
    /// Names the window. The large picture reaches up behind the toolbar.
    func pictureTitle(_ title: String) -> some View {
        navigationTitle(title)
    }
#endif

    /// Belongs on a large picture that starts at the very top of the screen.
    @ViewBuilder
    func reachesTopOfScreen() -> some View {
#if os(iOS)
        modifier(TopPicture())
#else
        self
#endif
    }

    /// Names a main screen for its Back button and VoiceOver, and adds the Profile button. The tab bar already
    /// shows the name, so it isn't repeated at the top.
    /// - Parameter hasTopPicture: Whether a large picture takes care of the top of the screen.
    @ViewBuilder
    func mainTitle(_ title: String, hasTopPicture: Bool = false) -> some View {
#if os(tvOS)
        toolbar(.hidden, for: .navigationBar)
#elseif os(macOS)
        navigationTitle(title)
#else
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .hidesTitle()
            .modifier(ProfileButton())
            .modifier(ClearTopBar(isOn: !hasTopPicture))
#endif
    }

#if !os(tvOS)
    /// Hides a title that the screen already makes obvious. Back buttons and VoiceOver still use it.
    @ViewBuilder
    func hidesTitle() -> some View {
        if #available(iOS 18.0, *) {
            toolbar(removing: .title)
        } else {
            toolbar {
                ToolbarItem(placement: .principal) {
                    Color.clear.accessibilityHidden(true)
                }
            }
        }
    }
#endif

#if os(iOS)
    /// Otherwise a sheet's Done button hides while someone searches.
    @ViewBuilder
    func keepsToolbarWhileSearching() -> some View {
        if #available(iOS 17.1, *) {
            searchPresentationToolbarBehavior(.avoidHidingContent)
        } else {
            self
        }
    }
#endif

    /// Lines up the icons and names in a list, and keeps its rows a comfortable width. Apple TV otherwise lets
    /// wide icons touch the name and hides white icons on the highlighted row.
    @ViewBuilder
    func alignedRows() -> some View {
#if os(tvOS)
        labelStyle(RowLabelStyle())
            // Keeps the highlighted first row clear of the screen's title.
            .contentMargins(.top, Style.groupSpacing, for: .scrollContent)
            .frame(maxWidth: Style.listWidth)
            .frame(maxWidth: .infinity)
            .preference(key: CenteredRowsKey.self, value: true)
#elseif os(macOS)
        self
#else
        contentMargins(.top, Style.topSpacing, for: .scrollContent)
            .listSectionSpacing(Style.groupSpacing)
            .modifier(ReadableRows())
#endif
    }

    /// The name at the top of any other screen.
    func screenTitle(_ title: String) -> some View {
        screenTitle(title, showsButton: false) { EmptyView() }
    }

    /// The name at the top of any other screen, with a button beside it.
    func screenTitle(
        _ title: String,
        showsButton: Bool = true,
        @ViewBuilder button: () -> some View
    ) -> some View {
#if os(tvOS)
        modifier(TVScreenTitle(title: title, showsButton: showsButton, button: button()))
#elseif os(macOS)
        navigationTitle(title)
            .toolbar {
                if showsButton {
                    ToolbarItem(placement: .primaryAction, content: button)
                }
            }
#else
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsButton {
                    ToolbarItem(placement: .primaryAction, content: button)
                }
            }
            .modifier(ClearTopBar(isOn: true))
#endif
    }

    /// A sheet that starts at half height. The system would let the screen behind show through it.
    @ViewBuilder
    func shortSheet() -> some View {
#if os(iOS)
        presentationDetents([.medium, .large])
            .presentationBackground(Style.page)
#elseif os(macOS)
        preference(key: ShortPopupKey.self, value: true)
#else
        self
#endif
    }

    /// A button around a card. Apple TV adds its own highlight, in the shape of the picture.
    @ViewBuilder
    func cardButton(isRound: Bool = false) -> some View {
#if os(tvOS)
        buttonStyle(.borderless)
            .buttonBorderShape(isRound ? .circle : .roundedRectangle(radius: Style.cornerRadius))
#else
        buttonStyle(.plain)
#endif
    }

    /// A thin line that shows where a white picture ends on a white page.
    @ViewBuilder
    func pictureEdge(_ outline: some Shape) -> some View {
#if !os(tvOS)
        overlay { outline.stroke(Color.primary.opacity(0.15), lineWidth: 1).clipShape(outline) }
#else
        self
#endif
    }

    /// Keeps the words below a picture clear of it while it's highlighted.
    @ViewBuilder
    func clearsHighlight() -> some View {
#if os(tvOS)
        modifier(HighlightClearance())
#else
        self
#endif
    }

    /// The main action on a screen. Apple TV highlights it in white, like every other button there.
    @ViewBuilder
    func prominentButton() -> some View {
#if os(tvOS)
        // Pure white when highlighted, instead of the system's gray.
        buttonStyle(.bordered)
            .tint(.white)
#else
        buttonStyle(ProminentButtonStyle())
#endif
    }

    /// Any other action. It stays gray, so the main one stands out.
    @ViewBuilder
    func quietButton() -> some View {
#if os(tvOS)
        // Pure white when highlighted, instead of the system's gray.
        buttonStyle(.bordered)
            .tint(.white)
#else
        buttonStyle(.bordered)
#if os(macOS)
            .controlSize(.large)
#else
            .tint(.gray)
            .foregroundStyle(.primary)
#endif
#endif
    }

    /// Screens on Apple TV that sit on a picture are always dark, like the picture.
    @ViewBuilder
    func overScene<Scene: View>(@ViewBuilder _ scene: () -> Scene) -> some View {
#if os(tvOS)
        background { scene() }
            .environment(\.colorScheme, .dark)
#else
        self
#endif
    }

    /// A box to type in, as tall as the buttons around it.
    @ViewBuilder
    func inputField() -> some View {
#if os(iOS)
        textFieldStyle(.plain)
            .padding(.horizontal, Style.spacing)
            .frame(minHeight: Style.iconButtonSize)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Style.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Style.cornerRadius)
                    .strokeBorder(Color(.systemGray))
                    .allowsHitTesting(false)
            }
#elseif os(macOS)
        textFieldStyle(.roundedBorder)
            .controlSize(.large)
#else
        self
#endif
    }

#if !os(tvOS)
    /// A large picture that still leaves room for what's below it, also when the screen is wide and short.
    func heroHeight(_ scale: CGFloat) -> some View {
        containerRelativeFrame(.vertical) { height, _ in
            min(Style.heroHeight * scale, max(height * 0.6, Style.shortestHero))
        }
    }
#endif

    /// Keeps a message in the middle of the screen from becoming one very long line.
    func centeredMessage() -> some View {
        frame(maxWidth: Style.readableWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The label of a full-size button.
    /// - Parameter fillsRow: Makes the button as wide as the fields above it in a list.
    func actionLabel(fillsRow: Bool = false) -> some View {
#if os(macOS)
        // Buttons on a Mac are as wide as their words, unless they stand below each other.
        frame(minWidth: fillsRow ? nil : Style.iconButtonSize * 2, maxWidth: fillsRow ? .infinity : nil, minHeight: Style.buttonHeight)
#else
        font(.headline)
            .frame(maxWidth: fillsRow ? .infinity : Style.actionWidth, minHeight: Style.buttonHeight)
#endif
    }

#if !os(tvOS)
    /// A round button that floats over a player's screen.
    func floatingControl() -> some View {
        labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
            .background(.regularMaterial, in: Circle())
            .contentShape([.interaction, .accessibility], Circle())
    }

    /// A plain white control over a darkened video.
    @ViewBuilder
    func playerControl(showsName: Bool = false) -> some View {
        if showsName {
            labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .fixedSize()
                .padding(.horizontal, Style.tightSpacing)
                .tapTarget()
        } else {
            labelStyle(.iconOnly)
                .font(.system(size: 20, weight: .semibold))
                .tapTarget()
        }
    }

    /// Play, pause, and skip in the middle of the video.
    func playerMainControl(isLarge: Bool = false) -> some View {
        labelStyle(.iconOnly)
            .font(.system(size: isLarge ? 44 : 30, weight: .semibold))
            .frame(width: Style.playButtonSize, height: Style.playButtonSize)
            .contentShape([.interaction, .accessibility], Circle())
    }
#endif

    /// Something few people need, which shouldn't look like the buttons that matter.
    @ViewBuilder
    func textButton() -> some View {
#if os(macOS)
        buttonStyle(.borderless)
#else
        self
#endif
    }

    /// Fills the window and centers what's in it, unless that's too tall. Other devices start at the top.
    @ViewBuilder
    func centeredInWindow() -> some View {
#if os(macOS)
        frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
#else
        self
#endif
    }

    /// Makes a small label easy to tap without making it look bigger.
    func tapTarget(alignment: Alignment = .center) -> some View {
#if !os(tvOS)
        frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize, alignment: alignment)
            .contentShape([.interaction, .accessibility], Rectangle())
#else
        self
#endif
    }

    /// A box that groups a few related controls.
    func panel() -> some View {
#if os(tvOS)
        let fill = Material.thinMaterial
#else
        // Solid, because the system fades buttons that can't be used yet almost completely on glass.
        let fill = Style.row
#endif
        return padding(Style.panelPadding)
            .frame(maxWidth: Style.readableWidth)
            .background(fill, in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
    }
}
