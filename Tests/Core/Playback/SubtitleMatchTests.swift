@testable import CinewispCore
import Foundation
import Testing

@Suite("Finding subtitles")
struct SubtitleMatchTests {
    @Test
    func theMostPromisingSubtitlesComeFirst() throws {
        let json = """
        [
          {"Id": "computer", "Name": "a", "DownloadCount": 900, "AiTranslated": true},
          {"Id": "popular", "Name": "b", "DownloadCount": 500, "HearingImpaired": true},
          {"Id": "signs", "Name": "c", "DownloadCount": 999, "Forced": true},
          {"Id": "rare", "DownloadCount": 2, "MachineTranslated": false},
          {"Id": "exact", "Name": "d", "IsHashMatch": true}
        ]
        """
        let matches = SubtitleMatch.ranked(try JSONDecoder().decode([SubtitleMatch].self, from: Data(json.utf8)))
        #expect(matches.map(\.id) == ["exact", "popular", "rare", "computer"])
        #expect(matches[0].isExactMatch)
        #expect(matches[1].describesSounds)
        #expect(matches[3].isMachineTranslated)
    }

    @Test
    func newSubtitlesAreFoundAlthoughTheNumbersChanged() {
        let before = MediaTracks(
            audio: [track(1, "English"), track(2, "Commentary")],
            subtitles: [track(3, "English")]
        )
        #expect(before.subtitlesAdded(since: before) == nil)

        let after = MediaTracks(
            audio: [track(2, "English"), track(3, "Commentary")],
            subtitles: [track(0, "English"), track(4, "English")]
        )
        // Both have the same name, so either is right.
        #expect(after.subtitlesAdded(since: before) != nil)
        #expect(after.audioIndex(matching: 2, in: before) == 3)
        #expect(after.audioIndex(matching: nil, in: before) == nil)

        let spanish = MediaTracks(audio: [], subtitles: [track(0, "Spanish"), track(4, "English")])
        #expect(spanish.subtitlesAdded(since: before)?.index == 0)
        #expect(spanish.audioIndex(matching: 2, in: before) == 2)
    }

    @Test(arguments: [
        (#"{"Policy": {"IsAdministrator": true}}"#, true),
        (#"{"Policy": {"IsAdministrator": false, "EnableSubtitleManagement": true}}"#, true),
        (#"{"Policy": {"IsAdministrator": false}}"#, false),
        ("{}", false)
    ])
    func onlySomePeopleMayAddSubtitles(json: String, isGranted: Bool) throws {
        let permission = try JSONDecoder().decode(UserPermissions.self, from: Data(json.utf8))
        #expect(permission.canAddSubtitles == isGranted)
    }

    private func track(_ index: Int, _ name: String) -> PlaybackTrack {
        PlaybackTrack(index: index, name: name, isDefault: false)
    }
}
