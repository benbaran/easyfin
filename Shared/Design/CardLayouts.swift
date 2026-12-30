import CinewispCore
import SwiftUI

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
