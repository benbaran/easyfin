@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test
    func downloadsTheOriginalFileWhenTheDeviceCanPlayIt() async throws {
        URLProtocolStub.handler = { request in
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
        let plan = try await client.downloadPlan(for: playbackItem(), maxBitrate: VideoQuality.automatic.downloadBitrate)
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
        URLProtocolStub.handler = { request in
            response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"avi","Size":9000,"RunTimeTicks":80000000,"SupportsDirectPlay":false,
              "SupportsTranscoding":true,
              "TranscodingUrl":"/videos/movie-id/stream.mp4?VideoBitrate=900&AudioBitrate=100&TranscodeReasons=VideoCodecNotSupported"}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = try await client.downloadPlan(for: playbackItem(), maxBitrate: 1_000)
        #expect(plan.request.url?.path == "/videos/movie-id/stream.mp4")
        #expect(plan.expectedBytes == 1_000)

        URLProtocolStub.handler = { request in response(to: request, json: #"{"MediaSources":[]}"#) }
        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.downloadPlan(for: playbackItem(), maxBitrate: 1_000)
        }
    }

    @Test
    func aLatePlaceNeverReplacesANewerOne() async throws {
        let paths = LockedValue<[String]>([])
        URLProtocolStub.handler = { request in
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

    @Test
    func reportsPlaybackLifecycle() async throws {
        let observedPaths = LockedValue<[String]>([])
        URLProtocolStub.handler = { request in
            let path = request.url?.path ?? ""
            observedPaths.mutate { $0.append(path) }
            #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
            let json = request.bodyData().flatMap {
                try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
            }
            #expect(json?["ItemId"] as? String == "movie-id")
            #expect(json?["MediaSourceId"] as? String == "source-id")
            #expect(json?["PlaySessionId"] as? String == "session-id")
            switch path {
            case "/Sessions/Playing":
                #expect(json?["PositionTicks"] as? Int64 == 0)
                #expect(json?["PlayMethod"] as? String == "DirectPlay")
                #expect((json?["CanSeek"] as? NSNumber)?.boolValue == true)
            case "/Sessions/Playing/Progress":
                #expect((json?["PositionTicks"] as? NSNumber)?.int64Value == 90_000_000)
                #expect((json?["IsPaused"] as? NSNumber)?.boolValue == false)
                #expect((json?["AudioStreamIndex"] as? NSNumber)?.intValue == 2)
                #expect((json?["SubtitleStreamIndex"] as? NSNumber)?.intValue == 4)
            case "/Sessions/Playing/Stopped":
                #expect((json?["PositionTicks"] as? NSNumber)?.int64Value == 90_000_000)
                #expect((json?["Failed"] as? NSNumber)?.boolValue == false)
            default:
                Issue.record("Unexpected playback lifecycle request path: \(path)")
            }
            return response(to: request, status: 204)
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = PlaybackPlan(
            itemID: "movie-id",
            url: serverURL,
            mediaSourceID: "source-id",
            playSessionID: "session-id",
            playMethod: "DirectPlay",
            startTimeTicks: 0,
            selectedAudioIndex: 2,
            selectedSubtitleIndex: 4
        )
        try await client.reportPlaybackStarted(plan)
        try await client.reportPlaybackProgress(
            plan,
            positionTicks: 90_000_000,
            isPaused: false
        )
        try await client.reportPlaybackStopped(plan, positionTicks: 90_000_000)

        #expect(observedPaths.value == [
            "/Sessions/Playing",
            "/Sessions/Playing/Progress",
            "/Sessions/Playing/Stopped"
        ])
    }

    @Test
    func loadsChaptersSegmentsAndTrickplayMetadata() async throws {
        URLProtocolStub.handler = { request in
            switch request.url?.path {
            case "/Items/movie-id":
                return response(
                    to: request,
                    json: """
                    {
                      "Chapters": [
                        {"StartPositionTicks":0,"Name":"Opening"},
                        {"StartPositionTicks":600000000,"Name":"The story"}
                      ],
                      "Trickplay": {
                        "movie-id": {
                          "320": {
                            "Width":320,
                            "Height":180,
                            "TileWidth":10,
                            "TileHeight":10,
                            "ThumbnailCount":150,
                            "Interval":10000
                          }
                        }
                      }
                    }
                    """
                )
            case "/MediaSegments/movie-id":
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"intro","Type":"Intro","StartTicks":0,"EndTicks":600000000}]}"#
                )
            case "/Videos/movie-id/Trickplay/320/0.jpg":
                return response(to: request, json: "")
            default:
                return response(to: request, status: 404)
            }
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let context = try await client.playbackContext(for: "movie-id")

        #expect(context.chapters.map(\.name) == ["Opening", "The story"])
        #expect(context.segments.first?.actionTitle == "Skip Intro")
        #expect(context.trickplay?.width == 320)
        #expect(context.trickplay?.tilePosition(for: 35)?.tileIndex == 0)
        #expect(context.trickplay?.tilePosition(for: 1_001)?.tileIndex == 1)
        #expect(try await client.trickplayTile(
            itemID: "movie-id",
            tileIndex: 0,
            width: 320,
            mediaSourceID: "source-id"
        ).isEmpty)
    }

    @Test
    func reportsUnauthorizedTrickplayRequests() async {
        defer { URLProtocolStub.handler = nil }
        URLProtocolStub.handler = { request in
            response(to: request, status: 401)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        await #expect(throws: JellyfinClientError.unauthorized) {
            try await client.trickplayTile(itemID: "item", tileIndex: 0, width: 320, mediaSourceID: nil)
        }
    }

    @Test
    func playbackPreparationIgnoresSupersededResults() {
        var generation = PlaybackPreparationGeneration()
        let first = generation.begin()
        let second = generation.begin()

        #expect(generation.isCurrent(first) == false)
        #expect(generation.isCurrent(second))
    }
}
