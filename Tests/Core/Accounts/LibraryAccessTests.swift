@testable import CinewispCore
import Foundation
import Testing

struct LibraryAccessTests {
    private let server = StubServer()
    private let saved = Saved()

    private final class Saved: @unchecked Sendable {
        private let lock = NSLock()
        private var permissions: [String: Any] = [:]

        func save(_ body: Data?) {
            let object = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            lock.withLock { permissions = object ?? [:] }
        }

        func value<Value>(_ name: String) -> Value? { lock.withLock { permissions[name] as? Value } }
    }

    private func client() throws -> JellyfinClient {
        server.reply = { [saved] request in
            switch (request.httpMethod ?? "GET", request.url?.path ?? "") {
            case ("GET", "/Library/MediaFolders"):
                return .init(json: #"""
                {"Items":[{"Id":"F137A2DD-21bb","Name":"Movies","CollectionType":"movies"},{"Id":"a6","Name":"Home Videos"},
                {"Id":"c1","Name":"Collections","CollectionType":"boxsets"},{"Id":"p1","Name":"Playlists","CollectionType":"playlists"}]}
                """#)
            case ("GET", "/Users/3"):
                return .init(json: #"{"Id":"3","Name":"Sam","Policy":{"EnableAllFolders":true,"EnabledFolders":[],"Kept":"as it was"}}"#)
            case ("POST", "/Users/3/Policy"):
                saved.save(request.bodyData())
                return .init(status: 204)
            default:
                return .init(status: 404)
            }
        }
        let address = try #require(URL(string: "https://library.test"))
        return server.client(for: JellyfinSession(serverURL: address, accessToken: "token", userID: "me", username: "Ana"))
    }

    @Test
    func sharesOnlyWhatWasChosenAndChangesNothingElse() async throws {
        let client = try client()
        let libraries = try await client.sharedLibraries()
        #expect(libraries.map(\.name) == ["Movies", "Home Videos"])

        try await client.setAccess(.only([libraries[0].id]), ofMember: "3")
        #expect(saved.value("EnableAllFolders") == false)
        // Collections and playlists only show what someone may watch, so they always come along.
        #expect(saved.value("EnabledFolders") == ["c1", "f137a2dd21bb", "p1"])
        #expect(saved.value("Kept") == "as it was")

        try await client.setAccess(.everything, ofMember: "3")
        #expect(saved.value("EnableAllFolders") == true)
        #expect(saved.value("EnabledFolders") == [String]())
    }

    @Test
    func saysWhenSomeoneIsNotThere() async throws {
        let client = try client()
        await #expect(throws: JellyfinClientError.requestFailed(404)) { try await client.setAccess(.everything, ofMember: "4") }
        #expect(!server.requestedPaths.contains("/Users/4/Policy"))
    }

    @Test(arguments: [
        (#"{"EnableAllFolders":true,"EnabledFolders":[]}"#, LibraryAccess.everything),
        (#"{"EnableAllFolders":false,"EnabledFolders":["F137A2DD-21bb"]}"#, .only(["f137a2dd21bb"])),
        (#"{"EnableAllFolders":false}"#, .only([])),
        ("{}", nil)
    ])
    func readsWhatSomeoneCanWatch(policy: String, access: LibraryAccess?) throws {
        let member = try JSONDecoder().decode(LibraryMember.self, from: Data(#"{"Id":"3","Name":"Sam","Policy":\#(policy)}"#.utf8))
        #expect(member.access == access)
        if let access {
            #expect(access.includes(SharedLibrary(id: "F137-A2DD21BB", name: "Movies")) == (access != .only([])))
        }
    }
}
