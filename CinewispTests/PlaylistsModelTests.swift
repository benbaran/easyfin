@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PlaylistsModelTests {
    @Test
    func createdRenamedAndDeletedPlaylistsStayInOrder() async throws {
        let playlists = try model(server: StubServer { request in
            switch (request.httpMethod, request.url?.path ?? "") {
            case ("POST", "/Playlists"): .init(json: #"{"Id":"new"}"#)
            case ("GET", let path) where path.hasSuffix("/new"):
                .init(json: #"{"Id":"new","Name":"Weekend","Type":"Playlist"}"#)
            case ("GET", _): .init(json: StubServer.items(["Party", "Road Trip"], type: "Playlist"))
            default: .init(json: "{}")
            }
        })
        try await playlists.load()
        #expect(playlists.all.map(\.name) == ["Party", "Road Trip"])

        try await playlists.create(named: "Weekend")
        #expect(playlists.all.map(\.name) == ["Party", "Road Trip", "Weekend"])

        let party = try #require(playlists.all.first)
        try await playlists.rename(party, named: "Birthday")
        #expect(playlists.all.map(\.name) == ["Birthday", "Road Trip", "Weekend"])

        let birthday = try #require(playlists.all.first)
        try await playlists.delete(birthday)
        #expect(playlists.all.map(\.name) == ["Road Trip", "Weekend"])
    }

    @Test
    func aFailedChangeKeepsThePlaylist() async throws {
        let playlists = try model(server: StubServer { request in
            request.httpMethod == "GET"
                ? .init(json: StubServer.items(["Party"], type: "Playlist"))
                : .init(status: 500)
        })
        try await playlists.load()
        let party = try #require(playlists.all.first)
        await #expect(throws: (any Error).self) { try await playlists.delete(party) }
        await #expect(throws: (any Error).self) { try await playlists.rename(party, named: "Birthday") }
        #expect(playlists.all == [party])
    }

    private func model(server: StubServer) throws -> PlaylistsModel {
        let store = CredentialStore(dataStore: MemoryCredentials())
        try store.save(StubServer.session(user: "ana"))
        let defaults = try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
        return AppState(credentialStore: store, defaults: defaults) { server.client(for: $0) }.playlists
    }
}
