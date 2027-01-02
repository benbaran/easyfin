@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test
    func downloadsTheOriginalFileWhenTheDeviceCanPlayIt() async throws {
        server.reply = { request in
            if request.url?.path == "/Users/Me" {
                return response(to: request, json: #"{"Policy":{"EnableContentDownloading":true}}"#)
            }
            if request.url?.path == "/Videos/movie-id/source/Subtitles/2/0/Stream.vtt" {
                return response(to: request, json: "WEBVTT")
            }
            #expect(request.url?.path == "/Items/movie-id/PlaybackInfo")
            return response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"mp4","Size":9000,"SupportsDirectPlay":true,"MediaStreams":[
              {"Type":"Subtitle","Index":2,"Language":"eng","IsTextSubtitleStream":true},
              {"Type":"Subtitle","Index":3,"Language":"eng","IsTextSubtitleStream":false}
            ]}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.canDownload())
        let plan = try await client.downloadPlan(for: playbackItem(), wishes: DownloadWishes(maxBitrate: VideoQuality.automatic.downloadBitrate))
        #expect(plan.request.url?.path == "/Videos/movie-id/stream")
        #expect(plan.request.url?.query()?.contains("static=true") == true)
        #expect(plan.expectedBytes == 9_000)
        // Pictures of words can't be saved as text.
        #expect(plan.subtitles.map(\.index) == [2])
        let subtitles = try await client.subtitleData(itemID: "movie-id", mediaSourceID: "source", index: 2)
        #expect(subtitles == Data("WEBVTT".utf8))
        #expect(VideoQuality.saveData.downloadBitrate < VideoQuality.automatic.downloadBitrate)
        #expect(VideoQuality.best.downloadBitrate > VideoQuality.automatic.downloadBitrate)
    }

    @Test
    func estimatesTheSizeOfADownloadTheServerConverts() async throws {
        server.reply = { request in
            response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"avi","Size":9000,"RunTimeTicks":80000000,"SupportsDirectPlay":false,
              "SupportsTranscoding":true,
              "TranscodingUrl":"/videos/movie-id/stream.mp4?VideoBitrate=900&AudioBitrate=100&TranscodeReasons=VideoCodecNotSupported"}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = try await client.downloadPlan(for: playbackItem(), wishes: DownloadWishes(maxBitrate: 1_000))
        #expect(plan.request.url?.path == "/videos/movie-id/stream.mp4")
        #expect(plan.expectedBytes == 1_000)

        server.reply = { request in response(to: request, json: #"{"MediaSources":[]}"#) }
        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.downloadPlan(for: playbackItem(), wishes: DownloadWishes(maxBitrate: 1_000))
        }
    }

    @Test
    func asksForAConvertedVideoInPieces() async throws {
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        server.reply = { request in
            switch request.url?.lastPathComponent {
            case "PlaybackInfo": response(to: request, json: Self.conversion(of: request))
            case "master.m3u8": response(to: request, json: "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nmain.m3u8?PlaySessionId=play")
            default: response(to: request, json: "#EXTM3U\n#EXT-X-MAP:URI=\"start.mp4\"\n#EXTINF:4,\n0.mp4\n#EXT-X-ENDLIST")
            }
        }
        let plan = try await client.downloadPlan(for: playbackItem(), wishes: DownloadWishes(maxBitrate: 1_000))
        #expect(plan.pieces?.addresses.map(\.path) == ["/videos/movie-id/start.mp4", "/videos/movie-id/0.mp4"])
        #expect(plan.pieces?.recipe == "/videos/movie-id/master.m3u8&AudioBitrate=100&VideoBitrate=900")
        #expect(plan.expectedBytes == 1_000)
        #expect(plan.expectedSeconds == 8)
    }

    /// Nothing may keep someone from a download only because their library is older.
    @Test
    func asksForASingleFileWhenThereIsNoListOfPieces() async throws {
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        server.reply = { request in
            request.url?.lastPathComponent == "PlaybackInfo"
                ? response(to: request, json: Self.conversion(of: request)) : response(to: request, status: 404)
        }
        let plan = try await client.downloadPlan(for: playbackItem(), wishes: DownloadWishes(maxBitrate: 1_000))
        #expect(plan.pieces == nil)
        #expect(plan.request.url?.path == "/videos/movie-id/stream.mp4")
    }

    @Test("A file with several languages can only be converted with one of them", arguments: [true, false])
    func namesTheLanguagesToChooseFrom(isOriginal: Bool) async throws {
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        server.reply = { request in
            let sound = request.jsonBody?["AudioStreamIndex"] as? Int ?? 1
            return response(to: request, json: """
            {"MediaSources":[{"Id":"source","SupportsDirectPlay":\(isOriginal),"DefaultAudioStreamIndex":\(sound),
              "TranscodingUrl":"/videos/movie-id/stream.mp4?AudioStreamIndex=\(sound)","MediaStreams":[
              {"Type":"Audio","Index":1,"Language":"jpn"},
              {"Type":"Audio","Index":2,"Language":"eng","Title":"Director's Commentary"},
              {"Type":"Audio","Index":3,"Language":"eng"},{"Type":"Audio","Index":4,"Language":"jpn"},
              {"Type":"Audio","Index":5},{"Type":"Subtitle","Index":6,"Language":"fra"}
            ]}]}
            """)
        }
        var wishes = DownloadWishes(maxBitrate: 1_000)
        let usual = try await client.downloadLanguages(for: playbackItem(), wishes: wishes)
        #expect(usual.map(\.code) == (isOriginal ? [] : ["jpn", "eng"]))
        #expect(usual.allSatisfy { $0.name != $0.code })

        // The one that it gets without a choice comes first.
        wishes.expectedLanguages = ExpectedLanguages(device: ["en-US"])
        let expected = try await client.downloadLanguages(for: playbackItem(), wishes: wishes)
        #expect(expected.map(\.code) == (isOriginal ? [] : ["eng", "jpn"]))

        wishes = DownloadWishes(languages: PlaybackLanguages(audio: "eng"), maxBitrate: 1_000)
        let plan = try await client.downloadPlan(for: playbackItem(), wishes: wishes)
        #expect(isOriginal || plan.request.url?.query()?.contains("AudioStreamIndex=3") == true)
    }

    @Test("An incomplete file ends where the server's pieces have no contents", arguments: [(1.0, false), (5.0, true), (9.0, true), (20.0, false)])
    func knowsWhereAnIncompleteFileEnds(seconds: Double, hasNothing: Bool) async throws {
        server.reply = { request in
            switch request.url?.lastPathComponent {
            case "master.m3u8": response(to: request, json: "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nmain.m3u8")
            case "main.m3u8": response(to: request, json: """
                #EXTM3U
                #EXT-X-MAP:URI="start.mp4"
                #EXTINF:4,\n0.mp4\n#EXTINF:4,\n1.mp4\n#EXTINF:4,\n2.mp4
                #EXT-X-ENDLIST
                """)
            case "2.mp4": response(to: request, json: String(repeating: " ", count: 24))
            default: response(to: request, json: String(repeating: "picture", count: 1_000))
            }
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let address = try #require(URL(string: "https://library.test/videos/movie-id/master.m3u8"))
        #expect(await client.hasNothing(after: seconds, in: address) == hasNothing)
        #expect(await client.isIncomplete(address))
        let file = try #require(URL(string: "https://library.test/videos/movie-id/stream.mp4"))
        #expect(await !client.hasNothing(after: seconds, in: file))
    }

    private static func conversion(of request: URLRequest) -> String {
        let profile = request.jsonBody?["DeviceProfile"] as? [String: Any]
        let wishes = profile?["TranscodingProfiles"] as? [[String: Any]]
        let file = wishes?.first?["Protocol"] as? String == "hls" ? "master.m3u8" : "stream.mp4"
        return """
        {"MediaSources":[{"Id":"source","Container":"avi","Size":9000,"RunTimeTicks":80000000,"SupportsDirectPlay":false,
          "SupportsTranscoding":true,"TranscodingUrl":"/videos/movie-id/\(file)?VideoBitrate=900&AudioBitrate=100&PlaySessionId=play"}]}
        """
    }

    @Test
    func aLatePlaceNeverReplacesANewerOne() async throws {
        let paths = LockedValue<[String]>([])
        server.reply = { request in
            paths.mutate { $0.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")") }
            return request.httpMethod == "GET"
                ? response(to: request, json: #"{"UserData":{"LastPlayedDate":"2026-01-02T10:00:00.1234567Z"}}"#)
                : response(to: request, json: #"{"PlaybackPositionTicks":50,"Played":false}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        func progress(_ day: String, isPlayed: Bool = false) throws -> OfflineProgress {
            OfflineProgress(
                itemID: "movie-id", userID: session().userID, positionTicks: 50, isPlayed: isPlayed,
                date: try Date("\(day)T10:00:00Z", strategy: .iso8601)
            )
        }
        #expect(try await client.send(progress("2026-01-01")) == nil)
        #expect(paths.value == ["GET /Items/movie-id"])

        #expect(try await client.send(progress("2026-01-03"))?.playbackPositionTicks == 50)
        #expect(paths.value.last == "POST /UserItems/movie-id/UserData")
        _ = try await client.send(progress("2026-01-03", isPlayed: true))
        #expect(paths.value.last?.contains("PlayedItems/movie-id") == true)
    }
}
