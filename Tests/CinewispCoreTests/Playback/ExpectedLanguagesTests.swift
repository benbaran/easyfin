@testable import CinewispCore
import Foundation
import Testing

struct ExpectedLanguagesTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let device: [String]
        /// The first track is the one the library would play.
        let audio: [String]
        var subtitles: [String] = []
        /// Which tracks to switch to, counted from the start of each list.
        var hears: Int?
        var reads: Int?

        init(_ name: String, _ device: [String], audio: [String], subtitles: [String] = [], hears: Int? = nil, reads: Int? = nil) {
            testDescription = name
            self.device = device
            self.audio = audio
            self.subtitles = subtitles
            self.hears = hears
            self.reads = reads
        }
    }

    @Test(arguments: [
        Case("already right", ["en-US"], audio: ["eng", "spa"]),
        Case("the device's language", ["es-MX"], audio: ["eng", "spa"], hears: 1),
        Case("either of the codes for one language", ["de-DE"], audio: ["eng", "ger"], hears: 1),
        Case("two letters", ["de-DE"], audio: ["en", "de"], hears: 1),
        Case("Latin America", ["es-MX"], audio: ["eng", "spa|Castilian", "spa|Latin American"], hears: 2),
        Case("Spain", ["es-ES"], audio: ["eng", "spa|Latino", "spa|Español (España)"], hears: 2),
        Case("Brazil by code", ["pt-BR"], audio: ["por", "pob"], hears: 1),
        Case("Portugal", ["pt-PT"], audio: ["pt-BR", "por"], hears: 1),
        Case("Canada", ["fr-CA"], audio: ["fre|VFF", "fre|VFQ"], hears: 1),
        Case("another variant is better than nothing", ["es-MX"], audio: ["eng", "spa|Castilian"], hears: 1),
        Case("a second language", ["ca-ES", "es-ES"], audio: ["jpn", "spa"], hears: 1),
        Case("no commentary", ["es-ES"], audio: ["eng", "spa|Director's Commentary", "spa"], hears: 2),
        Case("foreign with subtitles", ["en-GB"], audio: ["kor"], subtitles: ["spa", "eng"], reads: 1),
        Case("no subtitles that only cover signs", ["en-GB"], audio: ["kor"], subtitles: ["eng|forced"]),
        Case("words before pictures of words", ["en-GB"], audio: ["kor"], subtitles: ["eng|image", "eng"], reads: 1),
        Case("pictures of words before none", ["en-GB"], audio: ["kor"], subtitles: ["eng|image"], reads: 0),
        Case("traditional characters", ["zh-Hant-TW"], audio: ["eng"], subtitles: ["chi|Simplified", "chi|Traditional"], reads: 1),
        Case("no subtitles for something understood", ["es-MX", "en-US"], audio: ["eng"], subtitles: ["spa"]),
        Case("no guess about an unknown language", ["en-US"], audio: ["und"], subtitles: ["eng"]),
        Case("nothing that fits", ["fi-FI"], audio: ["eng", "spa"], subtitles: ["spa"])
    ])
    func startsWithWhatPeopleExpect(example: Case) throws {
        let source = try source(example)
        let expected = ExpectedLanguages(device: example.device)
        let audio = source.audioIndex(for: PlaybackLanguages(), orElse: expected)
        #expect(audio == example.hears)
        let subtitles = source.subtitleIndex(for: PlaybackLanguages(), orElse: expected, audioIndex: audio)
        #expect(subtitles == example.reads.map { $0 + example.audio.count })
    }

    @Test
    func whatSomeonePickedAlwaysWins() throws {
        let source = try source(Case("", [], audio: ["eng", "spa", "jpn"], subtitles: ["eng"]))
        let expected = ExpectedLanguages(device: ["es-MX"])
        #expect(source.audioIndex(for: PlaybackLanguages(audio: "jpn"), orElse: expected) == 2)
        #expect(source.subtitleIndex(for: PlaybackLanguages(audio: "jpn"), orElse: expected, audioIndex: 2) == nil)
        #expect(source.subtitleIndex(for: PlaybackLanguages(subtitles: .off), orElse: expected, audioIndex: 0) == nil)

        let account = AccountLanguages(hasAudioChoice: true, hasSubtitleChoice: true)
        let following = ExpectedLanguages(device: ["es-MX"], account: account)
        #expect(source.audioIndex(for: PlaybackLanguages(), orElse: following) == nil)
        #expect(source.subtitleIndex(for: PlaybackLanguages(), orElse: following, audioIndex: 2) == nil)
    }

    @Test
    func readsTheChoicesInAnAccount() throws {
        func account(_ json: String) throws -> AccountLanguages {
            try JSONDecoder().decode(AccountLanguages.self, from: Data(json.utf8))
        }
        #expect(try account("{}") == AccountLanguages())
        #expect(try account(#"{"Configuration":null}"#) == AccountLanguages())
        #expect(try account(#"{"Configuration":{"AudioLanguagePreference":"","SubtitleMode":"Default"}}"#) == AccountLanguages())
        #expect(try account(#"{"Configuration":{"AudioLanguagePreference":"jpn"}}"#) == AccountLanguages(hasAudioChoice: true))
        #expect(try account(#"{"Configuration":{"SubtitleLanguagePreference":"eng"}}"#) == AccountLanguages(hasSubtitleChoice: true))
        #expect(try account(#"{"Configuration":{"SubtitleMode":"None"}}"#) == AccountLanguages(hasSubtitleChoice: true))
    }

    private func source(_ example: Case) throws -> MediaSourceInfo {
        func stream(_ type: String, _ index: Int, _ words: String) -> [String: Any] {
            let parts = words.split(separator: "|").map(String.init)
            let note = parts.count > 1 ? parts[1] : ""
            return [
                "Type": type, "Index": index, "Language": parts[0], "Title": note,
                "IsForced": note == "forced", "IsTextSubtitleStream": note != "image"
            ]
        }
        let audio = example.audio.enumerated().map { stream("Audio", $0.offset, $0.element) }
        let subtitles = example.subtitles.enumerated().map { stream("Subtitle", $0.offset + audio.count, $0.element) }
        let json: [String: Any] = ["Id": "source", "DefaultAudioStreamIndex": 0, "MediaStreams": audio + subtitles]
        return try JSONDecoder().decode(MediaSourceInfo.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
