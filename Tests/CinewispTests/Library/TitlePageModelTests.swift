@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct TitlePageModelTests {
    @Test
    func aShowOpensAtTheEpisodeSomeoneIsWatching() async throws {
        let appState = try signedInAppState(server: library())
        let model = TitlePageModel(item: item("show", named: "Harbor", type: "Series"))
        #expect(model.playableItem == nil)
        #expect(model.playTitle == "Play")

        await model.load(appState: appState)
        #expect(model.season?.id == "season-2")
        #expect(model.episodes.map(\.id) == ["one", "two", "three"])
        #expect(model.playableItem?.id == "two")
        #expect(model.nextEpisodeID == "two")
        #expect(model.playTitle.hasPrefix("Resume "))
        #expect(model.errorMessage == nil)
    }

    @Test
    func anEpisodeLeadsToTheOneAfterIt() async throws {
        let appState = try signedInAppState(server: library())
        let model = TitlePageModel(item: item("two", named: "Two", type: "Episode"))
        await model.load(appState: appState)
        #expect(model.playableItem?.id == "two")
        #expect(model.playTitle == "Resume")
        #expect(model.otherEpisodes.map(\.id) == ["one", "three"])
        #expect(model.nextEpisodeID == "three")
    }

    @Test
    func aChangeElsewhereShowsHereToo() async throws {
        let appState = try signedInAppState(server: library())
        let model = TitlePageModel(item: item("two", named: "Two", type: "Episode"))
        await model.load(appState: appState)
        #expect(!model.isPlayed)

        let watched = UserData(playbackPositionTicks: 0, played: true, playedPercentage: 0, isFavorite: true)
        model.apply(ItemChange(itemID: "two", userData: watched))
        #expect(model.isPlayed)
        #expect(model.isFavorite)
        #expect(model.playTitle == "Play")
        #expect(model.episodes.first { $0.id == "two" }?.userData?.played == true)
        #expect(model.episodes.first { $0.id == "one" }?.userData?.played != true)
    }

    @Test
    func aFailedChangeIsExplainedAndGoesAwayWithTheNextOne() async throws {
        let appState = try signedInAppState(server: library(refusing: "/UserPlayedItems/two"))
        let model = TitlePageModel(item: item("two", named: "Two", type: "Episode"))
        await model.load(appState: appState)
        await model.togglePlayed(appState: appState)
        #expect(model.errorMessage != nil)
        #expect(!model.isUpdating)

        await model.toggleFavorite(appState: appState)
        #expect(model.errorMessage == nil)
        #expect(appState.actions.latestChange?.itemID == "two")
    }

    @Test
    func tappingTwiceChangesATitleOnce() async throws {
        let gate = Gate()
        let library = library()
        let server = StubServer { request in
            var reply = try library.reply(request)
            reply.gate = request.url?.path == "/UserPlayedItems/two" ? gate : nil
            return reply
        }
        let appState = try signedInAppState(server: server)
        let model = TitlePageModel(item: item("two", named: "Two", type: "Episode"))
        let first = Task { await model.togglePlayed(appState: appState) }
        #expect(await eventually { gate.isReached })
        await model.toggleFavorite(appState: appState)
        gate.open()
        await first.value
        #expect(!server.requestedPaths.contains { $0.hasPrefix("/UserFavoriteItems") })
        #expect(server.requestedPaths.filter { $0 == "/UserPlayedItems/two" }.count == 1)
        #expect(!model.isUpdating)
    }

    @Test
    func aTitleThatCannotLoadKeepsWhatTheListKnew() async throws {
        let appState = try signedInAppState(server: StubServer { _ in .init(status: 500) })
        let model = TitlePageModel(item: item("film", named: "Harbor", type: "Movie"))
        await model.load(appState: appState)
        #expect(model.item.name == "Harbor")
        #expect(model.playableItem?.id == "film")
        #expect(model.errorMessage != nil)
    }

    @Test
    func watchingSettingsSaveEachChangeAndNoticeOthers() throws {
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        let store = PlaybackPreferencesStore(defaults: defaults)
        store.update { $0.playbackSpeed = 1.5 }
        let settings = WatchingSettings(store: store)
        settings.autoplaysNextEpisode = false
        settings.videoQuality = .saveData
        #expect(store.load().autoplaysNextEpisode == false)
        #expect(store.load().videoQuality == .saveData)
        // Everything else stays as it was.
        #expect(store.load().playbackSpeed == 1.5)

        store.update { $0.videoQuality = .automatic }
        settings.reload()
        #expect(settings.videoQuality == .automatic)
        #expect(!settings.autoplaysNextEpisode)
    }

    private func item(_ id: String, named name: String, type: String) -> JellyfinItem {
        JellyfinItem(
            id: id,
            name: name,
            type: type,
            overview: nil,
            productionYear: nil,
            runTimeTicks: nil,
            imageTags: nil,
            backdropImageTags: nil,
            userData: nil
        )
    }

    /// A show with two seasons, halfway through the second episode of the later one.
    private func library(refusing refused: String? = nil) -> StubServer {
        let watching = #""UserData":{"PlaybackPositionTicks":600000000,"Played":false,"PlayedPercentage":10}"#
        let two = #"{"Id":"two","Name":"Two","Type":"Episode","SeriesId":"show","IndexNumber":2,"ParentIndexNumber":2,\#(watching)}"#
        let seasons = #"{"Items":[{"Id":"season-1","Name":"Season 1","Type":"Season","IndexNumber":1},"#
            + #"{"Id":"season-2","Name":"Season 2","Type":"Season","IndexNumber":2}],"TotalRecordCount":2}"#
        let episodes = #"{"Items":[{"Id":"one","Name":"One","Type":"Episode"},\#(two),"#
            + #"{"Id":"three","Name":"Three","Type":"Episode"}],"TotalRecordCount":3}"#
        return StubServer { request in
            let path = request.url?.path ?? ""
            if path == refused { return .init(status: 500) }
            return switch path {
            case "/Items/show": .init(json: #"{"Id":"show","Name":"Harbor","Type":"Series"}"#)
            case "/Items/two": .init(json: two)
            case "/Shows/NextUp": .init(json: #"{"Items":[\#(two)],"TotalRecordCount":1}"#)
            case "/Shows/show/Seasons": .init(json: seasons)
            case "/Items": .init(json: episodes)
            case let path where path.hasSuffix("/LocalTrailers") || path.hasSuffix("/SpecialFeatures"): .init(json: "[]")
            case let path where path.hasPrefix("/User"): .init(json: #"{"Played":false,"IsFavorite":true}"#)
            default: .init(json: StubServer.items([]))
            }
        }
    }

    private func signedInAppState(server: StubServer) throws -> AppState {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        return AppState(credentialStore: store, defaults: defaults) { server.client(for: $0) }
    }
}
