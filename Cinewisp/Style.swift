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
    static let libraryWidth: CGFloat = 300
    static let thumbnailSize: CGFloat = 80
    static let readableWidth: CGFloat = 584
    static let buttonHeight: CGFloat = 40
    static let iconButtonSize: CGFloat = 66
    static let logoSize: CGFloat = 96
    static let actionWidth: CGFloat = 520
    static let panelPadding: CGFloat = 32
    /// Keeps prompts clear of the video player's own controls.
    static let playerBottomSpacing: CGFloat = 80
#else
    static let sectionSpacing: CGFloat = 20
    static let cardSpacing: CGFloat = 12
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
    static let panelPadding: CGFloat = 16
    static let playButtonSize: CGFloat = 72
    static let previewWidth: CGFloat = 176
    /// Lifts a message above the play button.
    static let playerCenterClearance: CGFloat = 140
#endif

    /// The icon's violet, behind white text.
    static let accentFill = Color(red: 0.47, green: 0.13, blue: 0.80)

    /// The same violet for text and icons, lighter in dark mode so it stays readable.
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.76, green: 0.52, blue: 0.97, alpha: 1)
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
        grid(posterWidth, isLargeText: isLargeText)
    }

    static func libraryGrid(isLargeText: Bool) -> [GridItem] {
        grid(libraryWidth, isLargeText: isLargeText)
    }

    private static func grid(_ width: CGFloat, isLargeText: Bool) -> [GridItem] {
        [GridItem(.adaptive(minimum: cardWidth(width, isLargeText: isLargeText)), spacing: cardSpacing, alignment: .top)]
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

/// A heading that opens everything in its row.
struct SectionLink<Destination: View>: View {
    let title: String
    @ViewBuilder let destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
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
    @ViewBuilder let heading: Heading
    @ViewBuilder let cards: Cards

    var body: some View {
        VStack(alignment: .leading, spacing: Style.spacing) {
            heading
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

extension CardRow where Heading == SectionTitle {
    init(title: String, @ViewBuilder cards: () -> Cards) {
        self.init(heading: { SectionTitle(title) }, cards: cards)
    }
}

/// A title's picture, name, and one line of details. Used wherever a title appears as a card.
struct MediaCard: View {
    enum Shape {
        /// A wide picture, for titles that start playing.
        case wide
        /// A tall poster, for titles that open.
        case poster
        /// A poster for something new. Titles that play start right away; new episodes show their show's poster.
        case recent
        /// A small wide picture with only a name, for libraries.
        case library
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

    var body: some View {
        VStack(alignment: .leading, spacing: Style.tightSpacing) {
            artwork
            ZStack(alignment: .topLeading) {
                if isInRow {
                    // A long name in a row would otherwise shrink its own picture to make room.
                    caption(name: "\n", details: " ")
                        .hidden()
                }
                caption(name: name, details: details)
            }
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        .multilineTextAlignment(.leading)
        .frame(width: fillsWidth ? nil : cardWidth, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var isInRow: Bool {
        !fillsWidth && shape != .library && !dynamicTypeSize.isAccessibilitySize
    }

    private func caption(name: String, details: String) -> some View {
        VStack(alignment: .leading, spacing: Style.tightSpacing) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            if shape != .library {
                // An empty line keeps every card in a grid the same height.
                Text(details.isEmpty ? " " : details)
                    .font(.caption)
                    .foregroundStyle(Style.detail)
                    .lineLimit(isInRow ? 1 : nil)
            }
        }
    }

    private var artwork: some View {
        Color.clear
            .aspectRatio(pictureShape, contentMode: .fit)
            .overlay {
                AuthenticatedArtworkImage(
                    client: client,
                    item: shape == .recent ? item.posterSource : item,
                    type: shape == .wide ? "Wide" : "Primary",
                    maxWidth: isWide ? Int(cardWidth * 3) : 600,
                    contentMode: isWide ? .fill : .fit
                )
            }
            .background(Style.artworkBackground)
            .overlay(alignment: .bottomTrailing) {
                if shape == .wide || shape == .recent, item.isPlayable {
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
        if !isWide, isFavorite || isWatched {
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

    private var pictureShape: CGFloat {
        if isWide { return 16 / 9 }
        // Album covers are square.
        return ["MusicAlbum", "MusicArtist", "Audio"].contains(item.type) ? 1 : 2 / 3
    }

    private var isWide: Bool { shape == .wide || shape == .library }

    private var cardWidth: CGFloat {
        let widths: [Shape: CGFloat] = [.wide: Style.wideCardWidth, .library: Style.libraryWidth]
        let width = Style.cardWidth(
            widths[shape] ?? Style.posterWidth,
            isLargeText: dynamicTypeSize.isAccessibilitySize
        )
#if os(iOS)
        // An iPad has room for larger pictures.
        return horizontalSizeClass == .regular ? width * 1.25 : width
#else
        return width
#endif
    }

    /// A new episode is easier to recognize by its show.
    private var name: String {
        shape == .recent && item.type == "Episode" ? item.seriesName ?? item.name : item.name
    }

    private var detailParts: [String] {
        if shape == .library { return [] }
        if shape == .recent, item.type == "Episode" { return [item.numberedName].compactMap { $0 } }
        let duration = showsProgress ? item.remainingDuration : item.duration
        let first = shape == .wide ? item.episodeLabel : item.productionYear.map(String.init)
        return [first, duration].compactMap { $0 }
    }

    private var details: String { detailParts.joined(separator: " · ") }

    private var accessibilitySummary: String {
        ([name] + detailParts).joined(separator: ", ")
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
            .sheet(isPresented: $isShowingProfile) {
                AccountView()
            }
    }
}
#endif

#if os(tvOS)
private struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Style.spacing) {
            configuration.icon
                .foregroundStyle(.primary)
                .frame(width: Style.thumbnailSize)
            configuration.title
        }
    }
}
#endif

extension View {
    /// The name at the top of a main screen, with the Profile button. Apple TV shows both in the tab bar.
    @ViewBuilder
    func mainTitle(_ title: String) -> some View {
#if os(tvOS)
        toolbar(.hidden, for: .navigationBar)
#else
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inlineLarge)
            .modifier(ProfileButton())
#endif
    }

    /// The color of buttons and icons. Apple TV turns a highlighted button this color,
    /// and only white keeps its name easy to read from the sofa.
    func appTint() -> some View {
#if os(tvOS)
        tint(.white)
#else
        tint(Style.accent)
#endif
    }

    /// Lines up the icons and names in a list. Apple TV otherwise lets wide icons touch the name,
    /// and hides white icons on the highlighted row.
    @ViewBuilder
    func alignedRows() -> some View {
#if os(tvOS)
        labelStyle(RowLabelStyle())
#else
        self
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
#else
        self
#endif
    }

    /// The label of a full-size button.
    func actionLabel() -> some View {
        font(.headline)
            .frame(maxWidth: Style.actionWidth, minHeight: Style.buttonHeight)
    }

    /// A button that floats over a video. Apple TV shows its name too, which is easier to follow from the sofa.
    @ViewBuilder
    func floatingControl(showsName: Bool = false) -> some View {
#if os(tvOS)
        font(.headline)
#else
        if showsName {
            labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Style.spacing)
                .frame(minHeight: Style.iconButtonSize)
                .background(.regularMaterial, in: Capsule())
                .contentShape([.interaction, .accessibility], Capsule())
        } else {
            labelStyle(.iconOnly)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
                .background(.regularMaterial, in: Circle())
                .contentShape([.interaction, .accessibility], Circle())
        }
#endif
    }

#if os(iOS)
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

    /// The button around a floating control. Apple TV draws the shape itself.
    @ViewBuilder
    func floatingButton() -> some View {
#if os(tvOS)
        buttonStyle(.bordered)
            .tint(.white)
#else
        buttonStyle(.plain)
#endif
    }

    /// Makes a small label easy to tap without making it look bigger.
    func tapTarget() -> some View {
#if os(iOS)
        frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize)
            .contentShape([.interaction, .accessibility], Rectangle())
#else
        self
#endif
    }

    /// A box that groups a few related controls.
    func panel(_ material: Material = .thinMaterial) -> some View {
        padding(Style.panelPadding)
            .frame(maxWidth: Style.readableWidth)
            .background(material, in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
    }
}
