import CinewispCore
import Foundation
import Testing

/// What VoiceOver reads for the short details on the screen.
@Suite
struct SpokenDetailsTests {
    @Test
    func readsAnEpisodeInWholeWords() throws {
        let episode = try item(#"""
        {"Id":"1","Name":"A New Beginning","Type":"Episode","SeriesName":"The Great Story","ParentIndexNumber":2,"IndexNumber":4,
        "RunTimeTicks":39000000000,"UserData":{"PlaybackPositionTicks":3000000000,"Played":false}}
        """#)
        #expect(episode.spokenDuration == "1 hour, 5 minutes")
        #expect(episode.spokenRemainingDuration == "1 hour left")
        #expect(episode.spokenNumberedName == "Season 2, Episode 4, A New Beginning")
        #expect(episode.spokenEpisodeLabel == "The Great Story, Season 2, Episode 4")
    }

    @Test
    func leavesOutWhatIsNotKnown() throws {
        let movie = try item(#"{"Id":"1","Name":"Film","Type":"Movie"}"#)
        #expect(movie.spokenDuration == nil)
        #expect(movie.spokenRemainingDuration == nil)
        #expect(movie.spokenEpisodeLabel == nil)
        #expect(movie.spokenNumberedName == "Film")
    }

    @Test(arguments: [(3_725.9, "1 hour, 2 minutes, 5 seconds"), (61, "1 minute, 1 second"), (0, "0 seconds"), (.nan, "0 seconds")])
    func readsAPositionInWholeWords(seconds: Double, words: String) {
        #expect(SpokenTime.text(seconds: seconds) == words)
    }

    private func item(_ json: String) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }
}
