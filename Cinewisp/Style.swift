import SwiftUI

/// The one place for sizes and colors, so every screen looks the same. Screens shouldn't choose their own.
enum Style {
    static let tightSpacing: CGFloat = 4
    static let spacing: CGFloat = 12

#if os(tvOS)
    static let sectionSpacing: CGFloat = 40
    static let cardSpacing: CGFloat = 32
    static let cornerRadius: CGFloat = 12
    static let wideCardWidth: CGFloat = 380
    static let posterWidth: CGFloat = 220
    static let thumbnailSize: CGFloat = 80
    static let readableWidth: CGFloat = 584
    static let buttonHeight: CGFloat = 40
    static let iconButtonSize: CGFloat = 66
    static let logoSize: CGFloat = 96
    static let actionWidth: CGFloat = 520
    static let panelPadding: CGFloat = 32
#else
    static let sectionSpacing: CGFloat = 20
    static let cardSpacing: CGFloat = 12
    static let cornerRadius: CGFloat = 10
    static let wideCardWidth: CGFloat = 220
    static let posterWidth: CGFloat = 108
    static let thumbnailSize: CGFloat = 44
    static let readableWidth: CGFloat = 480
    /// With the padding a button adds, this makes a 44-point target.
    static let buttonHeight: CGFloat = 32
    static let iconButtonSize: CGFloat = 44
    static let logoSize: CGFloat = 56
    static let actionWidth: CGFloat = 320
    static let panelPadding: CGFloat = 16
#endif

    /// The icon's violet, behind white text.
    static let accentFill = Color(red: 0.54, green: 0.17, blue: 0.89)

    /// The same violet for text and icons, lighter in dark mode so it stays readable.
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.69, green: 0.40, blue: 0.94, alpha: 1)
            : UIColor(accentFill)
    })

    /// For less important text. The system's secondary color is too faint for small text.
    static let detail = Color.primary.opacity(0.7)

    static let artworkBackground = LinearGradient(
        colors: [accent.opacity(0.45), .black],
        startPoint: .top,
        endPoint: .bottom
    )

    static func posterGrid(isLargeText: Bool) -> [GridItem] {
        [GridItem(.adaptive(minimum: cardWidth(posterWidth, isLargeText: isLargeText)), spacing: cardSpacing, alignment: .top)]
    }

    /// Very large text needs a wider card to stay readable.
    static func cardWidth(_ width: CGFloat, isLargeText: Bool) -> CGFloat {
        isLargeText ? width * 1.5 : width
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
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)
    }
}

/// A heading with a row of cards that scrolls sideways.
struct CardRow<Cards: View, Accessory: View>: View {
    let title: String
    @ViewBuilder let cards: Cards
    @ViewBuilder let accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: Style.spacing) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title)
                Spacer(minLength: Style.spacing)
                accessory
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Style.cardSpacing) {
                    cards
                }
                .padding(.horizontal)
            }
            // Lets the highlighted card grow past the edge of its row.
            .scrollClipDisabled()
        }
#if os(tvOS)
        .focusSection()
#endif
    }
}

extension CardRow where Accessory == EmptyView {
    init(title: String, @ViewBuilder cards: () -> Cards) {
        self.init(title: title, cards: cards) { EmptyView() }
    }
}

/// A title's picture, name, and one line of details. Used wherever a title appears as a card.
struct MediaCard: View {
    enum Shape {
        /// A wide picture, for titles that start playing.
        case wide
        /// A tall poster, for titles that open.
        case poster
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let item: JellyfinItem
    let client: JellyfinClient?
    var shape = Shape.poster
    var showsProgress = false
    /// Grids choose the width themselves.
    var fillsWidth = false

    var body: some View {
        VStack(alignment: .leading, spacing: Style.tightSpacing) {
            artwork
            Text(item.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            // An empty line keeps every card in a row the same height.
            Text(details.isEmpty ? " " : details)
                .font(.caption)
                .foregroundStyle(Style.detail)
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
        .multilineTextAlignment(.leading)
        .frame(width: fillsWidth ? nil : cardWidth, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var artwork: some View {
        Color.clear
            .aspectRatio(shape == .wide ? 16 / 9 : 2 / 3, contentMode: .fit)
            .overlay {
                AuthenticatedArtworkImage(
                    client: client,
                    item: item,
                    type: shape == .wide ? "Backdrop" : "Primary",
                    maxWidth: shape == .wide ? Int(cardWidth * 2) : 600,
                    contentMode: shape == .wide ? .fill : .fit
                )
            }
            .background(Style.artworkBackground)
            .overlay(alignment: .bottomLeading) {
                if shape == .wide, item.isPlayable {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.5))
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) { marks }
            .overlay(alignment: .bottom) {
                if showsProgress {
                    progressBar
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
#if os(tvOS)
            .hoverEffect(.highlight)
#endif
    }

    @ViewBuilder
    private var marks: some View {
        let isFavorite = item.userData?.isFavorite == true
        let isWatched = item.userData?.played == true
        if shape == .poster, isFavorite || isWatched {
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

    private var progressBar: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.white.opacity(0.3))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Style.accent)
                        .frame(width: geometry.size.width * progress)
                }
        }
        .frame(height: 4)
    }

    private var progress: CGFloat {
        CGFloat(min(max(item.userData?.playedPercentage ?? 0, 0), 100) / 100)
    }

    private var cardWidth: CGFloat {
        Style.cardWidth(
            shape == .wide ? Style.wideCardWidth : Style.posterWidth,
            isLargeText: dynamicTypeSize.isAccessibilitySize
        )
    }

    private var detailParts: [String] {
        let duration = showsProgress ? item.remainingDuration : item.duration
        let first = shape == .wide ? item.episodeLabel : item.productionYear.map(String.init)
        return [first, duration].compactMap { $0 }
    }

    private var details: String { detailParts.joined(separator: " · ") }

    private var accessibilitySummary: String {
        ([item.name] + detailParts).joined(separator: ", ")
    }
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    /// A group in a list, with a heading that's easy to read.
    init(titled title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            Text(title).foregroundStyle(Style.detail)
        }
    }
}

/// A short note about something that went wrong, or worked, without taking over the screen.
struct MessageLabel: View {
    let message: String
    var isError = true

    var body: some View {
        Label {
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
        }
        .font(.subheadline)
    }
}

extension View {
    /// The name at the top of a main screen. Apple TV already shows it in the tab bar.
    @ViewBuilder
    func mainTitle(_ title: String) -> some View {
#if os(tvOS)
        toolbar(.hidden, for: .navigationBar)
#else
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inlineLarge)
#endif
    }

    /// The name at the top of any other screen.
    func screenTitle(_ title: String) -> some View {
#if os(tvOS)
        // The system's own title is too faint to read on Apple TV.
        toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
            }
        }
#else
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
#endif
    }

    /// A button around a card. Apple TV adds its own highlight to the picture.
    @ViewBuilder
    func cardButton() -> some View {
#if os(tvOS)
        buttonStyle(.borderless)
#else
        buttonStyle(.plain)
#endif
    }

    /// The main action on a screen.
    func prominentButton() -> some View {
        buttonStyle(.borderedProminent)
            .tint(Style.accentFill)
    }

    /// The label of a full-size button.
    func actionLabel() -> some View {
        font(.headline)
            .frame(maxWidth: Style.actionWidth, minHeight: Style.buttonHeight)
    }

    /// A button that floats over a video. Apple TV shows its name too, which is easier to follow from the sofa.
    func floatingControl() -> some View {
#if os(tvOS)
        font(.headline)
            .padding(.horizontal, Style.sectionSpacing / 2)
            .frame(minHeight: Style.iconButtonSize)
            .background(.thinMaterial, in: Capsule())
#else
        labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
            .background(.thinMaterial, in: Circle())
#endif
    }

    /// A box that groups a few related controls.
    func panel() -> some View {
        padding(Style.panelPadding)
            .frame(maxWidth: Style.readableWidth)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
    }
}
