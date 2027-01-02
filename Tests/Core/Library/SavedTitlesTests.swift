@testable import CinewispCore
import Foundation
import Testing

/// Searching, and opening titles that nobody opened before, without the library.
final class SavedTitlesTests {
    private let answers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))
    private let server = StubServer { request in
        let query = URLComponents(url: request.url ?? .temporaryDirectory, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return .init(json: query.contains { $0.name == "includeItemTypes" && $0.value == "Season,Episode" } ? episodes : titles)
    }

    private static let titles = """
    {"Items":[
      {"Id":"show","Name":"The Éclair Hour","Type":"Series","People":[
        {"Id":"kim","Name":"Kim","Type":"Actor"},{"Id":"lee","Name":"Lee","Type":"Actor"}]},
      {"Id":"film","Name":"Eclair","Type":"Movie","People":[{"Id":"kim","Name":"Kim","Type":"Director"}]},
      {"Id":"other","Name":"Another","Type":"Movie"}
    ],"TotalRecordCount":3}
    """
    private static let episodes = """
    {"Items":[
      {"Id":"special","Name":"Extra","Type":"Episode","SeriesId":"show","ParentIndexNumber":0,"IndexNumber":1},
      {"Id":"two","Name":"Two","Type":"Episode","SeriesId":"show","ParentIndexNumber":1,"IndexNumber":2},
      {"Id":"one","Name":"One","Type":"Episode","SeriesId":"show","ParentIndexNumber":1,"IndexNumber":1,
        "UserData":{"Played":true,"PlaybackPositionTicks":0}},
      {"Id":"specials","Name":"Specials","Type":"Season","SeriesId":"show","IndexNumber":0},
      {"Id":"first","Name":"Season 1","Type":"Season","SeriesId":"show","IndexNumber":1}
    ],"TotalRecordCount":5}
    """

    private var client: JellyfinClient { server.client(for: StubServer.session(user: "ana"), savedAnswers: answers) }

    @Test
    func findsNamesHoweverTheyAreWritten() async throws {
        try await saveEverything()
        func search(_ term: String, _ group: SearchGroup) async throws -> [String] {
            try await client.recalling.itemPage(searchTerm: term, itemTypes: group.itemTypes).items.map(\.id)
        }
        #expect(try await search("eclair", .shows) == ["show"])
        #expect(try await search("ÉCL", .movies) == ["film"])
        #expect(try await search("o", .episodes) == ["one", "two"])
        // The ones that begin with it come first.
        #expect(try await client.recalling.itemPage(searchTerm: "a", itemTypes: ["Movie"]).items.map(\.id) == ["other", "film"])
        let second = try await client.recalling.itemPage(searchTerm: "a", itemTypes: ["Movie"], startIndex: 1, limit: 5)
        #expect(second.items.map(\.id) == ["film"])
        #expect(second.totalRecordCount == 2)
        // Nothing found may only mean that it was never saved.
        await #expect(throws: JellyfinClientError.notConnected) { try await search("missing", .movies) }
    }

    @Test
    func aShowThatNobodyOpenedHasItsCastAndEpisodes() async throws {
        try await saveEverything()
        let client = client.recalling
        let show = try await client.item(id: "show")
        #expect(show.people?.map(\.id) == ["kim", "lee"])
        #expect(try await client.similarItems(to: "show").isEmpty)
        let seasons = try await client.seasons(for: "show")
        #expect(seasons.map(\.id) == ["specials", "first"])
        #expect(try await client.itemPage(parentID: "first").items.map(\.id) == ["one", "two"])
        #expect(try await client.episodeToPlay(in: show, seasons: seasons)?.id == "two")
        #expect(try await client.itemPage(personID: "kim", itemTypes: ["Movie"]).items.map(\.id) == ["film"])
        await #expect(throws: JellyfinClientError.notConnected) { try await client.item(id: "unknown") }
        await #expect(throws: JellyfinClientError.notConnected) { try await client.seasons(for: "film") }
    }

    /// The list is newer, but says less.
    @Test
    func aNewerAnswerCountsWithoutForgettingTheCast() async throws {
        try await saveEverything()
        server.reply = { _ in .init(json: #"{"Items":[{"Id":"film","Name":"Renamed","Type":"Movie"}],"TotalRecordCount":1}"#) }
        _ = try await client.itemPage(parentID: "movies")
        let film = try await client.recalling.item(id: "film")
        #expect(film.name == "Renamed")
        #expect(film.people?.count == 1)
        // Someone who leaves takes along what was read before, too.
        await answers.removeAnswers(forProfile: SavedProfile.identifier(for: client.session))
        await #expect(throws: JellyfinClientError.notConnected) { try await client.recalling.item(id: "film") }
    }

    @Test
    func savesDetailsOnceInAWhileAndOnlyAsManyPeopleAsAPageShows() async throws {
        let people = (0..<40).map { #"{"Id":"\#($0)","Name":"\#($0)"}"# }.joined(separator: ",")
        server.reply = { _ in
            .init(json: #"{"Items":[{"Id":"film","Name":"Film","Type":"Movie","People":[\#(people)]}],"TotalRecordCount":3}"#)
        }
        #expect(try await client.save(.titles, ofLibrary: "movies", startIndex: 0, noOlderThan: 60) == 1)
        #expect(try await client.save(.titles, ofLibrary: "movies", startIndex: 0, noOlderThan: 60) == 1)
        #expect(server.requestedPaths.count == 1)
        #expect(try await client.save(.titles, ofLibrary: "movies", startIndex: 2, noOlderThan: 60) == nil)
        #expect(try await client.recalling.item(id: "film").people?.count == 15)
    }

    private func saveEverything() async throws {
        for details in TitleDetails.allCases {
            #expect(try await client.save(details, ofLibrary: "library", startIndex: 0, noOlderThan: 60) == nil)
        }
    }
}
