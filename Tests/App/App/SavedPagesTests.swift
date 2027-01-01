@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Screens that show what they knew last, until the library answers.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct SavedPagesTests {
    private let store = CredentialStore(dataStore: MemoryCredentials())
    private let savedAnswers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))
    private let homeStore = HomeStore(directory: .temporaryDirectory.appending(path: "Home-\(UUID().uuidString)"))

    // MARK: Home

    @Test
    func homeAppearsBeforeTheLibraryAnswers() async throws {
        try store.save(StubServer.session(user: "ana"))
        let first = try app(library("Movies"))
        #expect(first.home.libraries.isEmpty)
        await first.home.load()
        #expect(first.home.libraries.map(\.name) == ["Movies"])

        let gate = Gate(), later = library("Movies", "Shows")
        let second = try app(StubServer { try later.reply($0).held(by: gate) })
        #expect(second.home.showsSavedHome)
        #expect(second.home.libraries.map(\.name) == ["Movies"])
        // Nobody asked the library yet, so an empty Home couldn't be told from one that's still loading.
        #expect(!second.home.hasLoadedLibraries)

        let loading = Task { await second.home.loadIfNeeded() }
        gate.open()
        await loading.value
        #expect(!second.home.showsSavedHome)
        #expect(second.home.libraries.map(\.name) == ["Movies", "Shows"])
        #expect(try app(library()).home.libraries.count == 2)
    }

    @Test
    func aLibraryThatIsAwayLeavesTheLastHomeWithANote() async throws {
        try store.save(StubServer.session(user: "ana"))
        await (try app(library("Movies"))).home.load()
        let appState = try app(StubServer { _ in .init(status: 500) })
        await appState.home.loadIfNeeded()
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(appState.home.noticeMessage != nil)
    }

    @Test
    func theLastHomeStaysWithItsPersonUntilTheyLeave() async throws {
        let ana = StubServer.session(user: "ana"), ben = StubServer.session(user: "ben")
        try store.save(ben)
        try store.save(ana)
        await (try app(library("Movies"))).home.load()
        let gate = Gate()
        let appState = try app(StubServer { _ in StubServer.Reply(status: 500).held(by: gate) })
        let profiles = appState.account.savedProfiles
        let bens = try #require(profiles.first { $0.session.userID == ben.userID })
        let anas = try #require(profiles.first { $0.session.userID == ana.userID })
        try appState.account.switchProfile(bens)
        #expect(appState.home.libraries.isEmpty)
        try appState.account.switchProfile(anas)
        #expect(appState.home.libraries.map(\.name) == ["Movies"])

        try appState.account.removeProfile(anas)
        #expect(appState.home.libraries.isEmpty)
        #expect(homeStore.home(forProfile: anas.id) == nil)
        gate.open()
    }

    @Test
    func signingOutLeavesNothingBehind() async throws {
        let session = StubServer.session(user: "ana")
        try store.save(session)
        let appState = try app(library("Movies"))
        await appState.home.load()
        let profileID = SavedProfile.identifier(for: session)
        #expect(homeStore.home(forProfile: profileID) != nil)
        appState.signOut()
        #expect(homeStore.home(forProfile: profileID) == nil)
    }

    // MARK: Title pages

    @Test
    func aPageOpensAtOnceTheSecondTime() async throws {
        try store.save(StubServer.session(user: "ana"))
        let gate = Gate(), isLate = Flag(), library = show()
        let appState = try app(StubServer { try library.reply($0).held(by: isLate.isSet ? gate : nil) })
        await TitlePageModel(item: Self.harbor).load(appState: appState)

        isLate.set()
        let model = TitlePageModel(item: Self.harbor)
        let loading = Task { await model.load(appState: appState) }
        #expect(await eventually { model.playableItem?.id == "two" })
        #expect(model.episodes.map(\.id) == ["one", "two"])
        #expect(model.season?.id == "season")
        gate.open()
        await loading.value
        #expect(model.errorMessage == nil)
    }

    @Test
    func aPageIsForgottenOnceItMayBeWrong() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try app(show())
        await TitlePageModel(item: Self.harbor).load(appState: appState)
        #expect(appState.titlePages.page(for: "show") != nil)
        // The show would start with the wrong episode.
        try await appState.actions.setPlayed(true, for: try #require(appState.titlePages.page(for: "show")?.episodeToPlay))
        #expect(appState.titlePages.page(for: "show") == nil)

        await TitlePageModel(item: Self.harbor).load(appState: appState)
        #expect(appState.titlePages.page(for: "show") != nil)
        appState.signOut()
        #expect(appState.titlePages.page(for: "show") == nil)
    }

    @Test
    func pagesAreOnlyKeptForAWhile() {
        let old = TitlePages(lifetime: .zero)
        old.keep(TitlePage(item: Self.harbor))
        #expect(old.page(for: "show") == nil)
        let pages = TitlePages()
        for number in 0..<30 {
            pages.keep(TitlePage(item: Self.item("\(number)")))
        }
        #expect(pages.page(for: "0") == nil)
        #expect(pages.page(for: "29") != nil)
    }

    // MARK: Without a connection

    @Test
    func whatSomeoneSawBeforeOpensWithoutAConnection() async throws {
        try store.save(StubServer.session(user: "ana"))
        let server = show()
        let first = try app(server)
        await TitlePageModel(item: Self.harbor).load(appState: first)
        await LibraryListModel(parentID: "shows", initialFilters: .defaults, isSeason: false).open(appState: first)
        await PlaylistPageModel(playlist: Self.item("list", type: "Playlist")).load(appState: first)

        server.reply = { _ in .init(failure: URLError(.notConnectedToInternet)) }
        let later = try app(server)
        let page = TitlePageModel(item: Self.harbor)
        await page.load(appState: later)
        #expect(page.item.name == "Harbor")
        #expect(page.episodes.map(\.id) == ["one", "two"])
        #expect(page.playableItem?.id == "two")
        #expect(page.errorMessage != nil)
        // It isn't news, so it's asked for again the next time.
        #expect(later.titlePages.page(for: "show") == nil)

        let list = LibraryListModel(parentID: "shows", initialFilters: .defaults, isSeason: false)
        await list.open(appState: later)
        #expect(list.pager.items.map(\.id) == ["one", "two"])
        #expect(list.pager.isOutOfDate)

        let playlist = PlaylistPageModel(playlist: Self.item("list", type: "Playlist"))
        await playlist.load(appState: later)
        #expect(playlist.items.map(\.id) == ["one"])

        // A title nobody opened yet only has what its list knew, and a list nobody opened has nothing.
        let unseen = TitlePageModel(item: Self.item("unseen"))
        await unseen.load(appState: later)
        #expect(unseen.item.name == "unseen")
        #expect(unseen.errorMessage != nil)
        let other = LibraryListModel(parentID: "movies", initialFilters: .defaults, isSeason: false)
        await other.open(appState: later)
        #expect(other.pager.errorMessage != nil)
        await savedAnswers.removeAll()
    }

    @Test
    func signingOutForgetsTheLibraryToo() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try app(show())
        await TitlePageModel(item: Self.harbor).load(appState: appState)
        let client = try #require(appState.client)
        #expect(try await client.recalling.item(id: "show").name == "Harbor")
        appState.signOut()
        for _ in 0..<50 where (try? await client.recalling.item(id: "show")) != nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        await #expect(throws: JellyfinClientError.notConnected) { try await client.recalling.item(id: "show") }
    }

    private static let harbor = item("show", type: "Series")

    private static func item(_ id: String, type: String = "Movie") -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil, runTimeTicks: nil, imageTags: nil,
            backdropImageTags: nil, userData: nil
        )
    }

    private func library(_ names: String...) -> StubServer {
        StubServer { request in
            request.url?.path.hasSuffix("Views") == true
                ? .init(json: StubServer.items(names, type: "CollectionFolder")) : .init(json: StubServer.items([]))
        }
    }

    private func show() -> StubServer {
        let two = #"{"Id":"two","Name":"Two","Type":"Episode","SeriesId":"show","IndexNumber":2,"ParentIndexNumber":1}"#
        return StubServer { request in
            let path = request.url?.path ?? ""
            return switch path {
            case "/Items/show": .init(json: #"{"Id":"show","Name":"Harbor","Type":"Series"}"#)
            case "/Shows/NextUp": .init(json: #"{"Items":[\#(two)],"TotalRecordCount":1}"#)
            case "/Shows/show/Seasons":
                .init(json: #"{"Items":[{"Id":"season","Name":"Season 1","Type":"Season","IndexNumber":1}],"TotalRecordCount":1}"#)
            case "/Items": .init(json: #"{"Items":[{"Id":"one","Name":"One","Type":"Episode"},\#(two)],"TotalRecordCount":2}"#)
            case "/Playlists/list/Items": .init(json: StubServer.items(["one"]))
            case let path where path.hasSuffix("/LocalTrailers") || path.hasSuffix("/SpecialFeatures"): .init(json: "[]")
            case let path where path.hasPrefix("/User"): .init(json: #"{"Played":true}"#)
            default: .init(json: StubServer.items([]))
            }
        }
    }

    private func app(_ server: StubServer) throws -> AppState {
        AppState.forTest(store: store, server: server, homeStore: homeStore, savedAnswers: savedAnswers)
    }
}
