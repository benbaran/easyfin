@testable import CinewispCore
import Foundation
import Testing

@Suite
struct JellyfinItemTests {
    @Test
    func identifiesPlayableItems() throws {
        let decoder = JSONDecoder()
        let movie = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"1","Name":"Film","Type":"Movie"}"#.utf8))
        let episode = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"2","Name":"Episode","Type":"Episode"}"#.utf8))
        let series = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"3","Name":"Show","Type":"Series"}"#.utf8))

        #expect(movie.isPlayable)
        #expect(episode.isPlayable)
        #expect(!series.isPlayable)
    }

    @Test
    func formatsDurations() throws {
        let decoder = JSONDecoder()
        let short = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"1","Name":"Short","RunTimeTicks":1500000000}"#.utf8))
        let feature = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"2","Name":"Feature","RunTimeTicks":78000000000}"#.utf8))
        let unknown = try decoder.decode(JellyfinItem.self, from: Data(#"{"Id":"3","Name":"Unknown"}"#.utf8))

        #expect(short.duration == "2m")
        #expect(feature.duration == "2h 10m")
        #expect(unknown.duration == nil)
    }

    @Test
    func aTitleWithoutANameDoesNotHideTheOthers() throws {
        let json = #"{"Items":[{"Id":"1","Name":null},{"Id":"2"},{"Id":"3","Name":"Film"}],"TotalRecordCount":3}"#
        let page = try JSONDecoder().decode(ItemsResponse.self, from: Data(json.utf8))
        #expect(page.items.map(\.name) == ["Untitled", "Untitled", "Film"])
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(JellyfinItem.self, from: Data(#"{"Name":"Film"}"#.utf8))
        }
    }
}
