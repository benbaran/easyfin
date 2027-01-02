@testable import CinewispCore
import Foundation
import Testing

/// What the library hears about a title that it keeps in two files.
@Suite
struct JellyfinClientPartsTests {
    private let server = StubServer()
    private let marks = Marks()

    @Test
    func theTitleGoesOnUntilTheLastFileEnds() async throws {
        let client = makeClient(place: #"{"PlaybackPositionTicks":0,"Played":true}"#)
        let parts = try await client.parts(of: title)
        try await client.settle(parts[0], stoppedAt: 600_000_000)
        // Five seconds before the end of the first file, and not watched.
        #expect(marks.all == ["POST /UserItems/film/UserData 550000000 false"])
        try await client.settle(parts[1], stoppedAt: 600_000_000)
        #expect(marks.all.last == "POST /UserPlayedItems/film")
        #expect(marks.all.count == 2)
    }

    @Test
    func stoppingInTheMiddleOnlyMattersAfterTheFirstFile() async throws {
        let client = makeClient(place: #"{"PlaybackPositionTicks":300000000,"Played":false}"#)
        let parts = try await client.parts(of: title)
        try await client.settle(parts[0], stoppedAt: 300_000_000)
        try await client.settle(title, stoppedAt: 300_000_000)
        #expect(marks.all.isEmpty)
        try await client.settle(parts[1], stoppedAt: 300_000_000)
        #expect(marks.all == ["POST /UserItems/film/UserData 550000000 false"])
    }

    @Test
    func markingATitleMarksEveryFile() async throws {
        let client = makeClient(place: #"{"PlaybackPositionTicks":0,"Played":true}"#)
        _ = try await client.setPlayed(true, forAllOf: title)
        #expect(marks.all == ["POST /UserPlayedItems/rest", "POST /UserPlayedItems/film"])
        _ = try await client.forgetPosition(ofAllOf: title)
        #expect(marks.all.suffix(2) == ["POST /UserItems/rest/UserData 0", "POST /UserItems/film/UserData 0"])
        #expect(try await client.length(of: title) == 1_000_000_000)
    }

    private let title = JellyfinItem(
        id: "film", name: "Film", type: "Movie", overview: nil, productionYear: nil,
        runTimeTicks: 600_000_000, imageTags: nil, backdropImageTags: nil, userData: nil, partCount: 2
    )

    private func makeClient(place: String) -> JellyfinClient {
        server.reply = { [marks] request in
            let path = request.url?.path ?? ""
            switch path {
            case "/Items/film":
                return .init(json: #"{"Id":"film","Name":"Film","RunTimeTicks":600000000,"PartCount":2}"#)
            case "/Videos/film/AdditionalParts":
                return .init(
                    json: #"{"Items":[{"Id":"rest","Name":"File","RunTimeTicks":400000000}],"TotalRecordCount":1}"#
                )
            default:
                if let method = request.httpMethod, method != "GET" {
                    let body = request.bodyData().flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                    let values = [
                        (body?["PlaybackPositionTicks"] as? Int).map(String.init), (body?["Played"] as? Bool).map(String.init)
                    ]
                    marks.add(([method, path] + values.compactMap { $0 }).joined(separator: " "))
                }
                return .init(json: place)
            }
        }
        return server.client(for: StubServer.session(user: "ana"))
    }
}

private final class Marks: @unchecked Sendable {
    private let lock = NSLock()
    private var marks: [String] = []

    var all: [String] { lock.withLock { marks } }

    func add(_ mark: String) { lock.withLock { marks.append(mark) } }
}
