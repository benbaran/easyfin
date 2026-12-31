@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct LibraryListModelTests {
    @Test
    func aLibraryRemembersItsFiltersAndAsksWithThem() async throws {
        let server = library()
        let appState = try makeAppState(server)
        let model = LibraryListModel(parentID: "movies", initialFilters: .defaults, isSeason: false)
        await model.open(appState: appState)
        #expect(!model.hasChosenFilters)
        #expect(model.filterOptions.genres == ["Drama"])
        #expect(model.pager.items.map(\.id) == ["one", "two"])

        var chosen = model.filters
        chosen.genre = "Drama"
        await model.apply(chosen, appState: appState)
        #expect(model.hasChosenFilters)
        #expect(model.pager.items.map(\.id) == ["drama"])

        let again = LibraryListModel(parentID: "movies", initialFilters: .defaults, isSeason: false)
        await again.open(appState: appState)
        #expect(again.filters == chosen)
        let another = LibraryListModel(parentID: "shows", initialFilters: .defaults, isSeason: false)
        await another.open(appState: appState)
        #expect(!another.hasChosenFilters)
    }

    @Test
    func aGenresPageStartsWithItsGenreEveryTime() async throws {
        let appState = try makeAppState(library())
        var drama = LibraryFilters.defaults
        drama.genre = "Drama"
        let model = LibraryListModel(parentID: nil, initialFilters: drama, isSeason: false)
        await model.open(appState: appState)
        #expect(!model.hasChosenFilters)
        #expect(model.pager.items.map(\.id) == ["drama"])

        await model.apply(.defaults, appState: appState)
        let again = LibraryListModel(parentID: nil, initialFilters: drama, isSeason: false)
        await again.open(appState: appState)
        #expect(again.filters == drama)
        #expect(appState.choices.filters.load(for: "all-items") == .defaults)
    }

    @Test
    func aListWorksWithoutFilterOptions() async throws {
        let library = library()
        let appState = try makeAppState(StubServer { request in
            request.url?.path.hasPrefix("/Years") == true ? .init(status: 500) : try library.reply(request)
        })
        let model = LibraryListModel(parentID: "movies", initialFilters: .defaults, isSeason: false)
        await model.open(appState: appState)
        #expect(model.filterOptions == .empty)
        #expect(model.pager.items.count == 2)
        #expect(model.pager.errorMessage == nil)
    }

    @Test
    func aShuffleStartsAnywhereInALongListAndPlaysNothingTwice() async throws {
        let appState = try makeAppState(StubServer { request in
            let isRandom = request.url?.query()?.lowercased().contains("random") == true
            return .init(json: StubServer.items(isRandom ? ["far-away"] : ["one", "two"], type: "Audio", total: 900))
        })
        let pager = ItemPager()
        #expect(await pager.songsToShuffle(from: .songs(albumID: nil), appState: appState).isEmpty == false)
        await pager.load(.music(.songs(albumID: nil)), appState: appState)
        #expect(await pager.songsToShuffle(from: .songs(albumID: nil), appState: appState).map(\.id) == ["far-away", "one", "two"])
        // Every song of a short list is already here.
        let songs = await pager.songsToShuffle(from: .albums(artistID: nil), appState: appState).map(\.id)
        #expect(songs.sorted() == ["one", "two"])
    }

    @Test
    func genresAreForgottenWithTheirPerson() async throws {
        let appState = try makeAppState(library())
        await appState.home.loadGenres()
        #expect(!appState.home.genres.isEmpty)
        appState.home.clear()
        #expect(appState.home.genres.isEmpty)
    }

    private func library() -> StubServer {
        StubServer { request in
            let path = request.url?.path ?? "", query = request.url?.query() ?? ""
            if path.hasPrefix("/Years") { return .init(json: StubServer.items(["2024"], type: "Year")) }
            if path.hasPrefix("/Genres") { return .init(json: StubServer.items(["Drama"], type: "Genre")) }
            if path.hasPrefix("/Studios") { return .init(json: StubServer.items([], type: "Studio")) }
            return .init(json: StubServer.items(query.contains("Drama") ? ["drama"] : ["one", "two"]))
        }
    }

    private func makeAppState(_ server: StubServer) throws -> AppState {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        return AppState(credentialStore: store, defaults: defaults) { server.client(for: $0) }
    }
}
