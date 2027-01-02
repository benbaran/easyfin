@testable import CinewispCore
import Foundation
import Testing

@Suite
struct LyricsTests {
    @Test
    func aTimedSongFollowsAlong() throws {
        let lyrics = try #require(Lyrics([("", 0), ("One", 50_000_000), ("", 100_000_000), (" Two ", 150_000_000), ("", 200_000_000)]))
        // Empty lines only count between two verses.
        #expect(lyrics.lines.map(\.text) == ["One", "", "Two"])
        #expect(lyrics.isTimed)
        #expect(lyrics.line(at: 4) == nil)
        #expect(lyrics.line(at: 5)?.text == "One")
        #expect(lyrics.line(at: 99)?.text == "Two")
    }

    @Test
    func withoutEveryTimeTheWordsStandStill() throws {
        let lyrics = try #require(Lyrics([("One", 50_000_000), ("Two", nil)]))
        #expect(!lyrics.isTimed)
        #expect(lyrics.line(at: 99) == nil)
        #expect(Lyrics([]) == nil)
        #expect(Lyrics([("", nil), (" ", nil)]) == nil)
    }

    @Test
    func asksTheLibraryForWordsAndSimilarSongs() async throws {
        let server = StubServer { request in
            switch request.url?.path {
            case "/Audio/song/Lyrics":
                return .init(json: #"{"Metadata":{},"Lyrics":[{"Text":"One","Start":50000000},{"Text":"Two","Start":90000000}]}"#)
            case "/Items/song/InstantMix":
                #expect(request.url?.query()?.contains("limit=100") == true)
                return .init(json: #"{"Items":[{"Id":"song","Name":"A","Type":"Audio"},{"Id":"film","Name":"B","Type":"MusicVideo"}],"TotalRecordCount":2}"#)
            default:
                return .init(status: 404)
            }
        }
        let client = server.client(for: StubServer.session(user: "ana"))
        #expect(try await client.lyrics(of: "song")?.lines.map(\.start) == [5, 9])
        #expect(try await client.lyrics(of: "other") == nil)
        let song = JellyfinItem(
            id: "song", name: "A", type: "Audio", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        #expect(song.hasSimilarSongs)
        #expect(try await client.similarSongs(to: song).map(\.id) == ["song"])
    }
}
