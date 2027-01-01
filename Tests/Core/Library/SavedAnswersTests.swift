@testable import CinewispCore
import Foundation
import Testing

/// Looking around a library that can't be reached.
@Suite
struct SavedAnswersTests {
    private let answers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))

    @Test
    func remembersAPageForWhenTheLibraryIsAway() async throws {
        let server = StubServer { _ in .init(json: StubServer.items(["one", "two"])) }
        let client = server.client(for: StubServer.session(user: "ana"), savedAnswers: answers)
        await #expect(throws: JellyfinClientError.notConnected) { try await client.recalling.itemPage(parentID: "movies") }
        _ = try await client.itemPage(parentID: "movies")

        server.reply = { _ in .init(failure: URLError(.cannotConnectToHost)) }
        #expect(try await client.recalling.itemPage(parentID: "movies").items.map(\.id) == ["one", "two"])
        // Another page, or another person's, isn't this one.
        await #expect(throws: JellyfinClientError.notConnected) { try await client.recalling.itemPage(parentID: "movies", startIndex: 2) }
        let other = server.client(for: StubServer.session(user: "ben"), savedAnswers: answers)
        await #expect(throws: JellyfinClientError.notConnected) { try await other.recalling.itemPage(parentID: "movies") }
        // Without being told to remember, an unreachable library is still a problem.
        await #expect(throws: JellyfinClientError.self) { try await client.itemPage(parentID: "movies") }
        await answers.removeAll()
    }

    @Test
    func anAddressThatChangedStillHasItsPages() async throws {
        let server = StubServer { _ in .init(json: StubServer.items(["one"])) }
        let session = StubServer.session(user: "ana")
        _ = try await server.client(for: session, savedAnswers: answers).itemPage(parentID: "movies")
        let away = session.using(try #require(URL(string: "https://away.test")))
        #expect(try await server.client(for: away, savedAnswers: answers).recalling.itemPage(parentID: "movies").items.count == 1)
        await answers.removeAll()
    }

    @Test
    func searchesAndBrokenAnswersAreNotKept() async throws {
        let server = StubServer { _ in .init(json: StubServer.items(["one"])) }
        let client = server.client(for: StubServer.session(user: "ana"), savedAnswers: answers)
        _ = try await client.itemPage(searchTerm: "one")
        await #expect(throws: JellyfinClientError.notConnected) { try await client.recalling.itemPage(searchTerm: "one") }

        _ = try await client.itemPage(parentID: "movies")
        // The sign-in page of a hotel's network, for example.
        server.reply = { _ in .init(json: "<html></html>") }
        await #expect(throws: JellyfinClientError.decodingFailed) { try await client.itemPage(parentID: "movies") }
        #expect(try await client.recalling.itemPage(parentID: "movies").items.count == 1)
        await answers.removeAll()
    }

    @Test
    func asksAgainOnlyWhenTheAnswerIsOld() async throws {
        let server = StubServer { _ in .init(json: StubServer.items(["one"])) }
        let client = server.client(for: StubServer.session(user: "ana"), savedAnswers: answers)
        for _ in 0..<3 { _ = try await client.reusingAnswers(for: 60).itemPage(parentID: "movies") }
        #expect(server.requestedPaths.count == 1)
        _ = try await client.reusingAnswers(for: 0).itemPage(parentID: "movies")
        #expect(server.requestedPaths.count == 2)
        await answers.removeAll()
    }

    @Test
    func someoneWhoLeavesTakesTheirPagesAlong() async throws {
        let server = StubServer { _ in .init(json: StubServer.items(["one"])) }
        let ana = StubServer.session(user: "ana"), ben = StubServer.session(user: "ben")
        for session in [ana, ben] { _ = try await server.client(for: session, savedAnswers: answers).itemPage(parentID: "movies") }

        // This one is still on its way when Ana leaves.
        let removal = await answers.removal
        await answers.removeAnswers(forProfile: SavedProfile.identifier(for: ana))
        await answers.keep(Data("{}".utf8), to: "late", profileID: SavedProfile.identifier(for: ana), since: removal)
        #expect(await answers.answer(to: "late", profileID: SavedProfile.identifier(for: ana)) == nil)
        await #expect(throws: JellyfinClientError.notConnected) {
            try await server.client(for: ana, savedAnswers: answers).recalling.itemPage(parentID: "movies")
        }
        #expect(try await server.client(for: ben, savedAnswers: answers).recalling.itemPage(parentID: "movies").items.count == 1)
        await answers.removeAll()
    }
}
