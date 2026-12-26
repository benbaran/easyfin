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
}
