import AppIntents
import CinewispCore
import CoreSpotlight

/// A movie, show, or video that Siri, Spotlight, and Shortcuts can name.
struct TitleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Movie or Show"
    static let defaultQuery = TitleQuery()

    let id: String
    let name: String
    let detail: String?

    init(_ item: JellyfinItem) {
        id = item.id
        name = item.name
        detail = item.episodeLabel ?? item.productionYear.map(String.init)
    }

    var displayRepresentation: DisplayRepresentation {
        if let detail {
            DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }
}

struct TitleQuery: EntityStringQuery {
    @Dependency private var appState: AppState

    @MainActor
    func entities(for identifiers: [String]) async throws -> [TitleEntity] {
        var titles: [TitleEntity] = []
        for identifier in identifiers {
            // One that was deleted from the library shouldn't hide the others.
            guard let item = try? await appState.outsideRequests.item(id: identifier) else { continue }
            titles.append(TitleEntity(item))
        }
        return titles
    }

    @MainActor
    func entities(matching name: String) async throws -> [TitleEntity] {
        try await appState.outsideRequests.titles(named: name).map(TitleEntity.init)
    }

    /// What's on Home, because that's what people ask for most.
    @MainActor
    func suggestedEntities() async throws -> [TitleEntity] {
        appState.home.titles.map(TitleEntity.init)
    }
}

struct PlayTitleIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a Movie or Show"
    static let description = IntentDescription("Starts a title from your library, or continues where you stopped.")
    static let openAppWhenRun = true

    @Parameter(title: "Title") var target: TitleEntity
    @Dependency private var appState: AppState

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$target)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        await appState.outsideRequests.playTitle(id: target.id)
        return .result()
    }
}

struct ContinueWatchingIntent: AppIntent {
    static let title: LocalizedStringResource = "Continue Watching"
    static let description = IntentDescription("Continues what you watched last, or the next episode.")
    static let openAppWhenRun = true

    @Dependency private var appState: AppState

    @MainActor
    func perform() async throws -> some IntentResult {
        await appState.outsideRequests.continueWatching()
        return .result()
    }
}

struct ShowTitleIntent: OpenIntent {
    static let title: LocalizedStringResource = "Show a Movie or Show"
    static let description = IntentDescription("Opens a title's page.")

    @Parameter(title: "Title") var target: TitleEntity
    @Dependency private var appState: AppState

    @MainActor
    func perform() async throws -> some IntentResult {
        await appState.outsideRequests.showTitle(id: target.id)
        return .result()
    }
}

struct CinewispShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ContinueWatchingIntent(),
            phrases: ["Continue watching in \(.applicationName)", "Resume \(.applicationName)"],
            shortTitle: "Continue Watching",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: PlayTitleIntent(),
            phrases: ["Play \(\.$target) in \(.applicationName)", "Watch \(\.$target) in \(.applicationName)"],
            shortTitle: "Play a Title",
            systemImageName: "film"
        )
    }
}

#if os(iOS)
@available(iOS 18.0, *)
extension TitleEntity: IndexedEntity {}
#endif

/// Tells the system which titles people can ask for. It forgets them when someone signs out or switches profiles.
@MainActor
enum SystemSearch {
    private static var latestUpdate: Task<Void, Never>?

    static func offer(_ items: [JellyfinItem]) {
        let titles = items.map(TitleEntity.init)
        let previous = latestUpdate
        latestUpdate = Task {
            // One at a time, so an older list never replaces a newer one.
            await previous?.value
            await update(titles)
        }
    }

    private static func update(_ titles: [TitleEntity]) async {
        CinewispShortcuts.updateAppShortcutParameters()
#if os(iOS)
        guard #available(iOS 18.0, *), CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        do {
            try await index.deleteAppEntities(ofType: TitleEntity.self)
            try await index.indexAppEntities(titles)
        } catch {
            Diagnostics.record("Updating Spotlight", in: .storage, error: error)
        }
#endif
    }
}
