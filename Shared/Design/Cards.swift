import CinewispCore
import SwiftUI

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
        if isFavorite || isWatched {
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

    private var showsMarks: Bool { addedState == nil && (!isWide || shape == .episode) }
    private var isFavorite: Bool { showsMarks && item.userData?.isFavorite == true }
    private var isWatched: Bool { showsMarks && item.userData?.played == true }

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
        ([name] + spokenDetails + [isFavorite ? "Favorite" : nil, isWatched ? "Watched" : nil].compactMap { $0 })
            .joined(separator: ", ")
    }

    /// The same details as below the picture, in whole words.
    private var spokenDetails: [String] {
        let length = [(item.duration, item.spokenDuration), (item.remainingDuration, item.spokenRemainingDuration)]
        let episode = [(item.episodeLabel, item.spokenEpisodeLabel), (item.numberedName, item.spokenNumberedName)]
        return detailParts.map { part in
            (length + episode).first { $0.0 == part }?.1 ?? part
        }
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

extension View {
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
}
