import CinewispCore
import Foundation
import Testing

@Suite("Subtitle playlists")
struct SubtitlePlaylistTests {
    @Test
    func theAppAnswersForThePlaylistsItCorrects() throws {
        let server = try #require(URL(string: "https://library.test/videos/1/master.m3u8?Tag=a%20b"))
        let app = try #require(SubtitlePlaylist.appURL(for: server))
        #expect(app.scheme == "cinewisp-https")
        #expect(SubtitlePlaylist.serverURL(for: app) == server)
        #expect(SubtitlePlaylist.serverURL(for: server) == nil)
    }

    @Test
    func onlySubtitleListsAreRoutedThroughTheApp() throws {
        let url = try #require(URL(string: "https://library.test/base/videos/1/master.m3u8?Tag=a"))
        let playlist = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",DEFAULT=YES,URI="1/Subtitles/3/subtitles.m3u8?S=30",LANGUAGE="en"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",URI="audio.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=4239068,SUBTITLES="subs"
        main.m3u8?VideoCodec=hevc,h264&Tag=a

        """
        #expect(SubtitlePlaylist.corrected(playlist, from: url) == """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",DEFAULT=YES,URI="cinewisp-https://library.test/base/videos/1/1/Subtitles/3/subtitles.m3u8?S=30",LANGUAGE="en"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",URI="audio.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=4239068,SUBTITLES="subs"
        https://library.test/base/videos/1/main.m3u8?VideoCodec=hevc,h264&Tag=a

        """)
    }

    @Test
    func subtitlesAreAskedForWithoutTheOffset() throws {
        let url = try #require(URL(string: "https://library.test/videos/1/Subtitles/3/subtitles.m3u8"))
        let playlist = "#EXTINF:30,\r\nstream.vtt?CopyTimestamps=true&AddVttTimeMap=true&StartPositionTicks=0\r\n#EXT-X-ENDLIST"
        let corrected = SubtitlePlaylist.corrected(playlist, from: url)
        #expect(corrected.contains(
            "https://library.test/videos/1/Subtitles/3/stream.vtt?CopyTimestamps=true&AddVttTimeMap=false&StartPositionTicks=0"
        ))
    }

    @Test(arguments: [(0.5, "-5000000"), (-2, "20000000")])
    func movedSubtitlesAreCountedFromAnotherMoment(delay: Double, start: String) throws {
        let url = try #require(URL(string: "https://library.test/videos/1/Subtitles/3/subtitles.m3u8"))
        let playlist = """
        #EXTM3U
        #EXTINF:30,
        stream.vtt?CopyTimestamps=true&AddVttTimeMap=true&StartPositionTicks=0&EndPositionTicks=300000000&ApiKey=k
        #EXTINF:12.5,
        stream.vtt?CopyTimestamps=true&AddVttTimeMap=true&StartPositionTicks=300000000&EndPositionTicks=425000000&ApiKey=k
        #EXT-X-ENDLIST
        """
        let moved = SubtitlePlaylist.corrected(playlist, from: url, delay: delay)
        let address = "https://library.test/videos/1/Subtitles/3/stream.vtt"
        #expect(moved.components(separatedBy: "stream.vtt").count == 2)
        #expect(moved.contains("#EXTINF:42.5,"))
        #expect(moved.contains("\(address)?ApiKey=k&CopyTimestamps=false&AddVttTimeMap=false&StartPositionTicks=\(start)\n"))
    }

    @Test
    func movingSubtitlesLeavesTheMainPlaylistAlone() throws {
        let url = try #require(URL(string: "https://library.test/videos/1/master.m3u8"))
        let playlist = "#EXTM3U\nmain.m3u8?Tag=a"
        #expect(SubtitlePlaylist.corrected(playlist, from: url, delay: 1) == SubtitlePlaylist.corrected(playlist, from: url))
    }

    @Test
    func aListThatCannotBeReadStaysAsItWas() throws {
        let url = try #require(URL(string: "https://library.test/master.m3u8"))
        let line = "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"subs\""
        #expect(SubtitlePlaylist.corrected(line, from: url) == line)
    }

    // MARK: Resuming

    @Test
    func aResumedVideoAsksTheAppForItsOpening() throws {
        let url = try #require(URL(string: "https://library.test/videos/1/master.m3u8"))
        let list = SubtitlePlaylist.corrected("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nmain.m3u8?Tag=a", from: url, holdsOpening: true)
        #expect(list == "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\ncinewisp-https://library.test/videos/1/main.m3u8?Tag=a")
        #expect(SubtitlePlaylist.corrected(Self.parts, from: url, holdsOpening: true) == """
        #EXTM3U
        #EXT-X-MAP:URI="cinewisp-https://library.test/videos/1/hls/-1.mp4?Tag=a"
        #EXTINF:3.0, nodesc
        https://library.test/videos/1/hls/0.mp4?Tag=a
        #EXTINF:3.0, nodesc
        https://library.test/videos/1/hls/1.mp4?Tag=a
        #EXTINF:1.5, nodesc
        https://library.test/videos/1/hls/2.mp4?Tag=a
        #EXT-X-ENDLIST
        """)
        #expect(SubtitlePlaylist.corrected(Self.parts, from: url).contains("#EXT-X-MAP:URI=\"hls/-1.mp4?Tag=a\""))
    }

    @Test(arguments: [(0.5, 0), (2.9, 0), (3, 1), (5.99, 1), (6.1, 2), (100, 2)])
    func findsThePartWithTheMomentSomeoneResumesAt(seconds: Double, part: Int) throws {
        let url = try #require(URL(string: "https://library.test/videos/1/main.m3u8"))
        let opening = try #require(SubtitlePlaylist.opening(of: Self.parts, from: url, resumingAt: seconds))
        #expect(opening.address.absoluteString == "https://library.test/videos/1/hls/-1.mp4?Tag=a")
        #expect(opening.part.absoluteString == "https://library.test/videos/1/hls/\(part).mp4?Tag=a")
    }

    @Test(arguments: ["#EXTM3U\n#EXTINF:3,\n0.ts", "#EXTM3U\n#EXT-X-MAP:URI=\"a.mp4\"", "#EXTM3U\nmain.m3u8", ""])
    func listsWithoutAnOpeningOrPartsHaveNothingToHold(playlist: String) throws {
        let url = try #require(URL(string: "https://library.test/videos/1/main.m3u8"))
        #expect(SubtitlePlaylist.opening(of: playlist, from: url, resumingAt: 1) == nil)
    }

    @Test(arguments: [
        ("/videos/1/master.m3u8?SegmentContainer=mp4", 1, true),
        ("/videos/1/master.m3u8?SegmentContainer=mp4", 0, false),
        ("/videos/1/master.m3u8?SegmentContainer=ts", 1, false),
        ("/videos/1/stream.mp4?static=true", 1, false)
    ])
    func onlyResumedMP4StreamsHoldTheirOpening(address: String, startTimeTicks: Int64, holds: Bool) throws {
        let plan = PlaybackPlan(
            itemID: "1",
            url: try #require(URL(string: "https://library.test\(address)")),
            mediaSourceID: nil,
            playSessionID: nil,
            playMethod: "Transcode",
            startTimeTicks: startTimeTicks
        )
        #expect(plan.resumesMP4Stream == holds)
    }

    private static let parts = """
    #EXTM3U
    #EXT-X-MAP:URI="hls/-1.mp4?Tag=a"
    #EXTINF:3.0, nodesc
    hls/0.mp4?Tag=a
    #EXTINF:3.0, nodesc
    hls/1.mp4?Tag=a
    #EXTINF:1.5, nodesc
    hls/2.mp4?Tag=a
    #EXT-X-ENDLIST
    """
}
