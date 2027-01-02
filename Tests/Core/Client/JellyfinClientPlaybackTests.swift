@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test(arguments: [
        ("Intro", "Skip Intro"), ("Recap", "Skip Recap"), ("Preview", "Skip Preview"),
        ("Outro", "Skip Credits"), ("Commercial", nil)
    ] as [(String, String?)])
    func namesWhatEachSkipButtonSkips(type: String, title: String?) {
        #expect(PlaybackSegment(id: "id", type: type, startTicks: 0, endTicks: 1).actionTitle == title)
    }

    @Test
    func describesSongsAndEpisodesOnTheLockScreen() {
        func item(type: String, seriesName: String? = nil, artists: [String]? = nil) -> JellyfinItem {
            JellyfinItem(
                id: "id", name: "Name", type: type, overview: nil, productionYear: nil,
                seriesName: seriesName, artists: artists, runTimeTicks: nil,
                imageTags: nil, backdropImageTags: nil, userData: nil
            )
        }
        #expect(item(type: "Audio", artists: ["One", "Two"]).nowPlayingArtist == "One, Two")
        #expect(item(type: "Audio", artists: []).nowPlayingArtist == nil)
        #expect(item(type: "Episode", seriesName: "Show").nowPlayingArtist == "Show")
        #expect(item(type: "Movie").nowPlayingArtist == nil)
    }

    @Test
    func negotiatesAudioPlaybackUsingAudioStream() async throws {
        server.reply = { request in
            #expect(request.url?.path == "/Items/song/PlaybackInfo")
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let profile = try #require(payload["DeviceProfile"] as? [String: Any])
            let direct = try #require(profile["DirectPlayProfiles"] as? [[String: Any]])
            let transcoding = try #require(profile["TranscodingProfiles"] as? [[String: Any]])
            #expect(direct.contains { $0["Type"] as? String == "Audio" })
            #expect(transcoding.contains { $0["Type"] as? String == "Audio" })
            return response(
                to: request,
                json: #"{"PlaySessionId":"session","MediaSources":[{"Id":"source","Container":"mp3","SupportsDirectPlay":true}]}"#
            )
        }
        let song = JellyfinItem(
            id: "song", name: "Song", type: "Audio", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        let plan = try await JellyfinClient(
            session: session(), urlSession: stubbedURLSession()
        ).playbackPlan(for: song)
        #expect(plan.url.path == "/Audio/song/stream")
        #expect(plan.playMethod == "DirectPlay")
    }

    @Test
    func usesServerTranscodeForUnsupportedAudio() async throws {
        server.reply = { request in
            response(
                to: request,
                json: #"""
                    {"PlaySessionId":"session","MediaSources":[{"Id":"source","SupportsDirectPlay":false,\#
                    "SupportsTranscoding":true,"TranscodingUrl":"/Audio/song/stream.mp3"}]}
                    """#
            )
        }
        let song = JellyfinItem(
            id: "song", name: "Song", type: "Audio", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        let plan = try await JellyfinClient(
            session: session(), urlSession: stubbedURLSession()
        ).playbackPlan(for: song)
        #expect(plan.url.path == "/Audio/song/stream.mp3")
        #expect(plan.playMethod == "Transcode")
    }

    @Test
    func negotiatesDirectPlayBeforeTranscoding() async throws {
        server.reply = { request in
            #expect(request.url?.path == "/Items/movie-id/PlaybackInfo")
            #expect(request.httpMethod == "POST")
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(payload["UserId"] as? String == "user-id")
            #expect(payload["StartTimeTicks"] as? Int64 == 123_456)
            #expect(payload["MediaSourceId"] as? String == "source-id")
            #expect(payload["AudioStreamIndex"] as? Int == 1)
            #expect(payload["SubtitleStreamIndex"] as? Int == -1)
            #expect(payload["EnableDirectPlay"] as? Bool == true)
            #expect((payload["DeviceProfile"] as? [String: Any])?["Name"] as? String == "Apple AVPlayer")
            return response(
                to: request,
                json: """
                {
                  "PlaySessionId": "session-id",
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "Container": "mp4",
                      "DefaultAudioStreamIndex": 1,
                      "DefaultSubtitleStreamIndex": 3,
                      "SupportsDirectPlay": true,
                      "SupportsDirectStream": false,
                      "SupportsTranscoding": true,
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8",
                      "MediaStreams": [
                        {"Type":"Video","Index":0},
                        {"Type":"Audio","Index":1,"LocalizedLanguage":"English","IsDefault":true},
                        {"Type":"Audio","Index":2,"Title":"Director's commentary","Language":"eng"},
                        {"Type":"Subtitle","Index":3,"LocalizedLanguage":"English","IsDefault":true},
                        {"Type":"Subtitle","Index":4,"Language":"spa"}
                      ]
                    }
                  ]
                }
                """
            )
        }

        let plan = try await JellyfinClient(
            session: session(),
            urlSession: stubbedURLSession()
        ).playbackPlan(
            for: playbackItem(),
            startTimeTicks: 123_456,
            audioStreamIndex: 1,
            subtitleStreamIndex: -1,
            mediaSourceID: "source-id"
        )

        #expect(plan.itemID == "movie-id")
        #expect(plan.mediaSourceID == "source-id")
        #expect(plan.playSessionID == "session-id")
        #expect(plan.playMethod == "DirectPlay")
        #expect(plan.startTimeTicks == 123_456)
        #expect(plan.audioTracks.map(\.name) == ["English", "Director's commentary"])
        #expect(plan.subtitleTracks.map(\.name) == ["English", "spa"])
        #expect(plan.selectedAudioIndex == 1)
        #expect(plan.selectedSubtitleIndex == -1)
        #expect(plan.url.path == "/Videos/movie-id/stream")
        #expect(plan.url.query()?.contains("static=true") == true)
        #expect(plan.url.query()?.contains("mediaSourceId=source-id") == true)
        #expect(plan.url.query()?.contains("api_key=") == false)
    }

    @Test(arguments: [(requested: 2, serverDefault: 1), (requested: nil, serverDefault: 2)] as [(requested: Int?, serverDefault: Int)])
    func preparesAStreamWhenTheChosenAudioIsNotTheFileDefault(requested: Int?, serverDefault: Int) async throws {
        server.reply = { request in
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let allowsDirectPlay = payload["EnableDirectPlay"] as? Bool == true
            if !allowsDirectPlay {
                #expect(payload["MediaSourceId"] as? String == "source-id")
                #expect(payload["AudioStreamIndex"] as? Int == 2)
            }
            return response(
                to: request,
                json: """
                {
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "DefaultAudioStreamIndex": \(serverDefault),
                      "SupportsDirectPlay": \(allowsDirectPlay),
                      "SupportsTranscoding": true,
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8?AudioStreamIndex=2",
                      "MediaStreams": [
                        {"Type":"Audio","Index":1,"IsDefault":true},
                        {"Type":"Audio","Index":2}
                      ]
                    }
                  ]
                }
                """
            )
        }

        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession())
            .playbackPlan(for: playbackItem(), audioStreamIndex: requested)

        #expect(plan.playMethod == "Transcode")
        #expect(plan.selectedAudioIndex == 2)
        #expect(plan.url.query()?.contains("AudioStreamIndex=2") == true)
    }

    @Test
    func requestsTextSubtitlesInsideTheStream() throws {
        let data = try JSONEncoder().encode(DeviceProfile())
        let profile = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let subtitles = try #require(profile["SubtitleProfiles"] as? [[String: String]])
        #expect(subtitles == [["Format": "vtt", "Method": "Hls"]])
    }

    /// The server takes the first that fits, and a stream must still hold its words.
    @Test
    func offersToShowTheWordsOfOriginalsOnlyAfterThoseInsideAStream() throws {
        let data = try JSONEncoder().encode(DeviceProfile(showsSubtitlesOfOriginals: true))
        let profile = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let subtitles = try #require(profile["SubtitleProfiles"] as? [[String: String]])
        #expect(subtitles.map { $0["Method"] } == ["Hls", "External"])
    }

    @Test
    func anOriginalStaysAsItIsWhenTheAppChoosesItsLanguage() async throws {
        let requests = LockedValue(0)
        server.reply = { request in
            requests.mutate { $0 += 1 }
            return response(to: request, json: """
            {"PlaySessionId":"play","MediaSources":[{"Id":"source","Container":"mp4","SupportsDirectPlay":true,"MediaStreams":[
              {"Type":"Audio","Index":1,"IsDefault":true},{"Type":"Audio","Index":2},
              {"Type":"Subtitle","Index":3,"IsTextSubtitleStream":true,"IsExternal":true},
              {"Type":"Subtitle","Index":4,"IsTextSubtitleStream":true}
            ]}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = try await client.playbackPlan(for: playbackItem(), audioStreamIndex: 2, choosesOriginalTracks: true)
        #expect(plan.isOriginal)
        #expect(plan.needsSoundChoice)
        #expect(plan.selectedAudioIndex == 2)
        #expect(plan.subtitleTracks.map(\.isExternal) == [true, false])
        let first = try await client.playbackPlan(for: playbackItem(), audioStreamIndex: 1, choosesOriginalTracks: true)
        #expect(!first.needsSoundChoice)
        #expect(requests.value == 2)
    }

    @Test
    func aStreamThatNobodyWatchesYetIsKeptOrThrownAway() async throws {
        let requests = LockedValue<[String]>([])
        server.reply = { request in
            requests.mutate { $0.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")") }
            #expect(request.url?.query()?.contains("playSessionId=play") == true)
            return response(to: request, json: "{}")
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        for method in ["Transcode", "DirectPlay"] {
            let plan = PlaybackPlan(
                itemID: "movie", url: try #require(URL(string: "http://localhost/video")), mediaSourceID: nil, playSessionID: "play",
                playMethod: method, startTimeTicks: 0
            )
            try await client.keepReady(plan)
            try await client.discard(plan)
        }
        // There's nothing to keep for a file that's sent as it is.
        #expect(requests.value == ["POST /Sessions/Playing/Ping", "DELETE /Videos/ActiveEncodings"])
    }

    @Test(arguments: [
        SubtitleChoice(requested: nil, serverDefault: nil, codecs: [DeviceScreen.current.streamedCodecs]),
        SubtitleChoice(requested: -1, serverDefault: 3, codecs: [DeviceScreen.current.streamedCodecs]),
        SubtitleChoice(requested: 3, serverDefault: nil, codecs: [DeviceScreen.current.streamedCodecs], isCorrected: true),
        SubtitleChoice(requested: nil, serverDefault: 3, codecs: [DeviceScreen.current.streamedCodecs], isCorrected: true),
        SubtitleChoice(usesServerPlaylists: true, requested: nil, serverDefault: nil, codecs: [DeviceScreen.current.streamedCodecs]),
        SubtitleChoice(usesServerPlaylists: true, requested: 3, serverDefault: nil, codecs: ["h264"]),
        SubtitleChoice(usesServerPlaylists: true, requested: nil, serverDefault: 3, codecs: [DeviceScreen.current.streamedCodecs, "h264"])
    ])
    fileprivate func subtitlesOnlyChangeTheVideoWhenTheServerMustTimeThem(_ choice: SubtitleChoice) async throws {
        let requestedCodecs = LockedValue<[String]>([])
        server.reply = { request in
            let body = try #require(request.bodyData())
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let profile = try #require(payload["DeviceProfile"] as? [String: Any])
            let video = try #require((profile["TranscodingProfiles"] as? [[String: Any]])?.first)
            let codec = try #require(video["VideoCodec"] as? String)
            #expect(video["Container"] as? String == (codec == "h264" ? "ts" : "mp4"))
            #expect(video["AudioCodec"] as? String == "aac,ac3,eac3")
            requestedCodecs.mutate { $0.append(codec) }
            return response(
                to: request,
                json: """
                {
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "SupportsDirectPlay": false,
                      "SupportsTranscoding": true,
                      "DefaultSubtitleStreamIndex": \(choice.serverDefault.map(String.init) ?? "null"),
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8"
                    }
                  ]
                }
                """
            )
        }

        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).playbackPlan(
            for: playbackItem(),
            subtitleStreamIndex: choice.requested,
            usesServerSubtitlePlaylists: choice.usesServerPlaylists
        )

        #expect(requestedCodecs.value == choice.codecs)
        #expect(plan.needsSubtitleCorrection == choice.isCorrected)
    }

    /// The server lists every text subtitle in a stream, unless it draws others into the picture.
    @Test(arguments: [
        (requested: -1, usesServerPlaylists: false, isHeld: true, isCorrected: true),
        (requested: 3, usesServerPlaylists: false, isHeld: true, isCorrected: true),
        (requested: 4, usesServerPlaylists: false, isHeld: false, isCorrected: true),
        // Without subtitles, a stream for a TV is of the kind whose lists aren't in time.
        (requested: -1, usesServerPlaylists: true, isHeld: false, isCorrected: false),
        (requested: 3, usesServerPlaylists: true, isHeld: true, isCorrected: false)
    ])
    func knowsWhichSubtitlesCanChangeWhileAVideoPlays(
        requested: Int, usesServerPlaylists: Bool, isHeld: Bool, isCorrected: Bool
    ) async throws {
        server.reply = { request in
            response(to: request, json: """
            {"MediaSources":[{"Id":"source-id","SupportsDirectPlay":false,"SupportsTranscoding":true,
            "TranscodingUrl":"/Videos/movie-id/master.m3u8","MediaStreams":[
            {"Type":"Subtitle","Index":3,"IsTextSubtitleStream":true},{"Type":"Subtitle","Index":4,"IsTextSubtitleStream":false}]}]}
            """)
        }
        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).playbackPlan(
            for: playbackItem(), subtitleStreamIndex: requested, usesServerSubtitlePlaylists: usesServerPlaylists
        )
        #expect(plan.holdsTextSubtitles == isHeld)
        #expect(plan.needsSubtitleCorrection == isCorrected)
        #expect(!plan.isOriginal)
    }

    @Test
    func resolvesTranscodedPlaybackUnderServerBasePath() async throws {
        server.reply = { request in
            response(
                to: request,
                json: """
                {
                  "PlaySessionId": "session-id",
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "SupportsDirectPlay": false,
                      "SupportsDirectStream": false,
                      "SupportsTranscoding": true,
                      "TranscodingUrl": "/Videos/movie-id/master.m3u8?playSessionId=session-id&Tag=a%20b%2Bc"
                    }
                  ]
                }
                """
            )
        }

        let baseURL = try #require(URL(string: "https://jellyfin.example/media"))
        let client = JellyfinClient(
            session: JellyfinSession(
                serverURL: baseURL,
                accessToken: "token",
                userID: "user-id",
                username: "viewer"
            ),
            urlSession: stubbedURLSession()
        )
        let plan = try await client.playbackPlan(for: playbackItem())

        #expect(plan.playMethod == "Transcode")
        #expect(plan.url.absoluteString == "https://jellyfin.example/media/Videos/movie-id/master.m3u8?playSessionId=session-id&Tag=a%20b%2Bc")
    }

    @Test(arguments: ["mkv", "mp4"])
    func directStreamUsesThePreparedStream(container: String) async throws {
        stubDirectStream(container: container, transcodingURL: #""/Videos/movie-id/master.m3u8?PlaySessionId=session-id""#)

        let plan = try await JellyfinClient(session: session(), urlSession: stubbedURLSession())
            .playbackPlan(for: playbackItem())

        #expect(plan.playMethod == "DirectStream")
        #expect(plan.url.path == "/Videos/movie-id/master.m3u8")
    }

    @Test
    func directStreamFallsBackToTheOriginalOnlyWhenAppleDevicesCanPlayIt() async throws {
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        stubDirectStream(container: "mov,mp4,m4a", transcodingURL: "null")
        let plan = try await client.playbackPlan(for: playbackItem())
        #expect(plan.playMethod == "DirectStream")
        #expect(plan.url.path == "/Videos/movie-id/stream")
        #expect(plan.url.query()?.contains("static=false") == true)
        #expect(plan.url.query()?.contains("mediaSourceId=source-id") == true)

        stubDirectStream(container: "mkv", transcodingURL: "null")
        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.playbackPlan(for: playbackItem())
        }
    }

    private func stubDirectStream(container: String, transcodingURL: String) {
        server.reply = { request in
            #expect(request.url?.path == "/Items/movie-id/PlaybackInfo")
            return response(
                to: request,
                json: """
                {
                  "PlaySessionId": "session-id",
                  "MediaSources": [
                    {
                      "Id": "source-id",
                      "Container": "\(container)",
                      "SupportsDirectPlay": false,
                      "SupportsDirectStream": true,
                      "SupportsTranscoding": true,
                      "TranscodingUrl": \(transcodingURL)
                    }
                  ]
                }
                """
            )
        }
    }

    @Test
    func rejectsPlaybackInfoErrorAsNoCompatiblePlayback() async {
        server.reply = { request in
            response(
                to: request,
                json: #"{"ErrorCode":"NoCompatibleStream","MediaSources":[]}"#
            )
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        await #expect(throws: JellyfinClientError.noCompatiblePlayback) {
            try await client.playbackPlan(for: playbackItem())
        }
    }

    @Test(arguments: [
        (200, "NotAllowed", JellyfinClientError.playbackNotAllowed),
        (200, "RateLimitExceeded", .tooManyVideosPlaying),
        (404, "", .titleMissing)
    ])
    func saysWhyTheLibraryRefusesToPlay(status: Int, code: String, expected: JellyfinClientError) async {
        server.reply = { request in
            response(to: request, status: status, json: #"{"ErrorCode":"\#(code)","MediaSources":[]}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        await #expect(throws: expected) {
            try await client.playbackPlan(for: playbackItem())
        }
        #expect(UserFacingError.message(for: expected) != UserFacingError.message(for: JellyfinClientError.requestFailed(500)))
    }

    @Test
    func convertsAVideoThatDidNotPlay() async throws {
        let requested = RequestBodies()
        server.reply = { request in
            requested.record(request)
            return response(to: request, json: """
            {"MediaSources":[{"Id":"source","Container":"mp4","RunTimeTicks":600000000,"SupportsTranscoding":true,
            "TranscodingUrl":"/master.m3u8?TranscodeReasons=ContainerNotSupported"}]}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let repackaged = try await client.playbackPlan(for: playbackItem())
        #expect(!repackaged.isConverted)
        #expect(repackaged.duration == 60)
        let converted = try await client.playbackPlan(for: playbackItem(), conversion: .everything)
        #expect(converted.isConverted)
        let flags = ["EnableDirectPlay", "EnableDirectStream", "AllowVideoStreamCopy", "AllowAudioStreamCopy"]
        #expect(flags.allSatisfy { requested.all.first?[$0] as? Bool == true })
        #expect(flags.allSatisfy { requested.all.last?[$0] as? Bool == false })

        // Only the sound is the problem, so the picture stays as it is.
        let withNewSound = try await client.playbackPlan(for: playbackItem(), conversion: .sound)
        #expect(!withNewSound.isConverted)
        #expect(flags.map { requested.all.last?[$0] as? Bool } == [false, true, true, false])
    }

    struct LanguageCase {
        var languages = PlaybackLanguages()
        var audio = 1
        var subtitles: Int?
    }

    @Test(arguments: [
        LanguageCase(),
        LanguageCase(languages: PlaybackLanguages(audio: "eng", subtitles: .off)),
        LanguageCase(languages: PlaybackLanguages(audio: "spa"), audio: 2),
        LanguageCase(languages: PlaybackLanguages(subtitles: .language("spa")), subtitles: 5),
        LanguageCase(languages: PlaybackLanguages(audio: "spa", subtitles: .language("eng")), audio: 2, subtitles: 3),
        LanguageCase(languages: PlaybackLanguages(audio: "fra", subtitles: .language("fra")))
    ])
    func startsWithTheLanguagesPickedBefore(expected: LanguageCase) async throws {
        server.reply = { request in
            let payload = try JSONSerialization.jsonObject(with: #require(request.bodyData())) as? [String: Any]
            let isFollowUp = payload?["AudioStreamIndex"] != nil || payload?["SubtitleStreamIndex"] != nil
            #expect(payload?["MaxStreamingBitrate"] as? Int == VideoQuality.dataSavingBitrate)
            #expect(!isFollowUp || payload?["MediaSourceId"] as? String == "source-id")
            return response(to: request, json: """
            {"PlaySessionId":"play-session","MediaSources":[{
              "Id":"source-id","Container":"mp4","SupportsDirectPlay":false,"SupportsDirectStream":true,
              "SupportsTranscoding":true,"TranscodingUrl":"/videos/movie-id/master.m3u8",
              "DefaultAudioStreamIndex":1,
              "MediaStreams":[
                {"Type":"Audio","Index":1,"Language":"eng","IsDefault":true},
                {"Type":"Audio","Index":2,"Language":"spa"},
                {"Type":"Subtitle","Index":3,"Language":"eng"},
                {"Type":"Subtitle","Index":4,"Language":"spa","IsForced":true},
                {"Type":"Subtitle","Index":5,"Language":"spa"}
              ]
            }]}
            """)
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let plan = try await client.playbackPlan(
            for: playbackItem(),
            languages: expected.languages,
            maxBitrate: VideoQuality.dataSavingBitrate
        )
        #expect(plan.selectedAudioIndex == expected.audio)
        #expect(plan.selectedSubtitleIndex == expected.subtitles)
        #expect(plan.audioTracks.map(\.language) == ["eng", "spa"])
    }

    @Test
    func choosingSubtitlesOffWinsOverTheServersDefault() async throws {
        let source = try JSONDecoder().decode(MediaSourceInfo.self, from: Data("""
        {"Id":"source-id","DefaultSubtitleStreamIndex":3,"MediaStreams":[
          {"Type":"Subtitle","Index":3,"Language":"eng"}
        ]}
        """.utf8))
        #expect(source.subtitleIndex(for: PlaybackLanguages(subtitles: .off)) == -1)
        #expect(source.subtitleIndex(for: PlaybackLanguages(subtitles: .language("eng"))) == nil)
        #expect(source.subtitleIndex(for: PlaybackLanguages()) == nil)
    }

    @Test
    func reportsPlaybackLifecycle() async throws {
        let observedPaths = LockedValue<[String]>([])
        server.reply = { request in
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
        server.reply = { request in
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
        server.reply = { request in
            response(to: request, status: 401)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        await #expect(throws: JellyfinClientError.unauthorized) {
            try await client.trickplayTile(itemID: "item", tileIndex: 0, width: 320, mediaSourceID: nil)
        }
    }
}

/// What the server was asked, in order.
private final class RequestBodies: @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []

    var all: [[String: Any]] { lock.withLock { bodies } }

    func record(_ request: URLRequest) {
        guard let data = request.bodyData(),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        lock.withLock { bodies.append(body) }
    }
}

private struct SubtitleChoice: Sendable {
    var usesServerPlaylists = false
    let requested: Int?
    let serverDefault: Int?
    let codecs: [String]
    var isCorrected = false
}
