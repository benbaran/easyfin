import CinewispCore
import SwiftUI
import WidgetKit

/// What you were watching, on the Home Screen. A tap plays it.
@main
struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ContinueWatching", provider: TitlesProvider()) { entry in
            ContinueWatchingView(titles: entry.titles)
        }
        .configurationDisplayName("Continue Watching")
        .description("Pick up where you left off with one tap.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct WidgetTitle: Identifiable {
    let id: String
    let name: String
    let detail: String?
    let progress: Double?
    let picture: UIImage?
    let playURL: URL?

    static let example = WidgetTitle(
        id: "example", name: "Your Movie", detail: "42m left", progress: 0.6, picture: nil, playURL: nil
    )
}

struct TitlesEntry: TimelineEntry {
    let date = Date.now
    let titles: [WidgetTitle]
}

struct TitlesProvider: TimelineProvider {
    func placeholder(in context: Context) -> TitlesEntry {
        TitlesEntry(titles: [.example])
    }

    func getSnapshot(in context: Context, completion: @escaping (TitlesEntry) -> Void) {
        let titles = savedTitles()
        completion(TitlesEntry(titles: titles.isEmpty && context.isPreview ? [.example] : titles))
    }

    /// The app says when something changes, so there is nothing to check in between.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TitlesEntry>) -> Void) {
        completion(Timeline(entries: [TitlesEntry(titles: savedTitles())], policy: .never))
    }

    private func savedTitles() -> [WidgetTitle] {
        let store = TopShelfStore()
        guard let snapshot = store.load() else { return [] }
        return snapshot.mostUseful.prefix(2).map { entry in
            WidgetTitle(
                id: entry.id,
                name: entry.title,
                detail: entry.subtitle,
                progress: entry.progress,
                picture: store.imageURL(for: entry).flatMap { UIImage(contentsOfFile: $0.path) },
                playURL: TopShelfDeepLink.playbackURL(profileID: snapshot.profileID, itemID: entry.id)
            )
        }
    }
}

struct ContinueWatchingView: View {
    @Environment(\.widgetFamily) private var family
    let titles: [WidgetTitle]

    var body: some View {
        if titles.isEmpty {
            nothingYet
        } else if family == .systemMedium, titles.count > 1 {
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(titles) { title in
                    if let url = title.playURL {
                        Link(destination: url) { TitleCard(title: title) }
                    } else {
                        TitleCard(title: title)
                    }
                }
            }
            .padding()
            .containerBackground(.background, for: .widget)
        } else {
            FullTitle(title: titles[0])
                .widgetURL(titles[0].playURL)
        }
    }

    private var nothingYet: some View {
        VStack(spacing: Self.spacing) {
            Image(systemName: "play.rectangle")
                .font(.title)
                .accessibilityHidden(true)
            Text("Movies and shows you start appear here.")
                .font(.footnote)
                .multilineTextAlignment(.center)
        }
        .padding()
        .containerBackground(.background, for: .widget)
    }

    static let spacing: CGFloat = 12
}

/// A picture with its name below, like the cards in the app.
private struct TitleCard: View {
    let title: WidgetTitle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { TitlePicture(picture: title.picture) }
                .overlay(alignment: .bottom) {
                    ProgressLine(progress: title.progress)
                        .padding(6)
                }
                .clipShape(.rect(cornerRadius: 10))
            TitleWords(title: title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays it")
    }
}

/// One title across the whole widget.
private struct FullTitle: View {
    let title: WidgetTitle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            TitleWords(title: title)
            ProgressLine(progress: title.progress)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            TitlePicture(picture: title.picture)
                .overlay {
                    // Keeps the words readable over a bright picture.
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays it")
    }
}

private struct TitleWords: View {
    let title: WidgetTitle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.name)
                .font(.subheadline.bold())
            if let detail = title.detail {
                Text(detail)
                    .font(.caption)
                    .opacity(0.8)
            }
        }
        .lineLimit(1)
    }
}

private struct TitlePicture: View {
    let picture: UIImage?

    var body: some View {
        if let picture {
            image(picture)
                .scaledToFill()
        } else {
            LinearGradient(colors: [Color(white: 0.36), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                .overlay {
                    Image(systemName: "film")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .accessibilityHidden(true)
        }
    }

    /// Someone who tints their Home Screen still sees what the picture shows.
    private func image(_ picture: UIImage) -> some View {
        let image = Image(uiImage: picture).resizable()
        return Group {
            if #available(iOS 18.0, *) {
                image.widgetAccentedRenderingMode(.fullColor)
            } else {
                image
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ProgressLine: View {
    let progress: Double?

    var body: some View {
        if let progress {
            Capsule()
                .fill(.white.opacity(0.35))
                .frame(height: 4)
                .overlay {
                    GeometryReader { space in
                        Capsule()
                            .fill(.white)
                            .frame(width: space.size.width * progress)
                    }
                }
                .accessibilityHidden(true)
        }
    }
}
