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

    @Test
    func aListThatCannotBeReadStaysAsItWas() throws {
        let url = try #require(URL(string: "https://library.test/master.m3u8"))
        let line = "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"subs\""
        #expect(SubtitlePlaylist.corrected(line, from: url) == line)
    }
}
