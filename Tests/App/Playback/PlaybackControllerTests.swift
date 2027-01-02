import AVFoundation
@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.fewVideosAtOnce, .timeLimit(.minutes(2)))
struct PlaybackControllerTests {
    private let defaults = MemoryDefaults()

    @Test
    func startsPlaybackAndTellsTheServer() async {
        let server = mediaServer()
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(controller.player != nil)
        #expect(controller.errorMessage == nil)
        #expect(controller.playbackPlan?.mediaSourceID == "source")
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing") })

        controller.stop()
        #expect(controller.player == nil)
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing/Stopped") })
    }

    @Test
    func thePictureNeverWaitsForTheServerToNoteTheStart() async {
        let answer = Gate()
        let media = mediaServer()
        let server = StubServer { request in
            try media.reply(request).held(by: request.url?.path == "/Sessions/Playing" ? answer : nil)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(controller.player?.rate == 1)

        // The server has to hear about the start before the end, or it would show the video as still playing.
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing") })
        controller.stop()
        #expect(!server.requestedPaths.contains("/Sessions/Playing/Stopped"))
        answer.open()
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing/Stopped") })
    }

    @Test
    func closingWhileTheServerIsAnsweringNeverStartsTheSound() async {
        let answer = Gate()
        let server = mediaServer(answersAfter: answer)
        let controller = makeController(server: server, queue: [Self.episode(1)])
        let preparation = Task { await controller.prepare() }
        #expect(await eventually { server.requestedPaths.contains { $0.hasSuffix("PlaybackInfo") } })
        controller.stop()
        answer.open()
        await preparation.value
        #expect(controller.player == nil)
        #expect(!server.requestedPaths.contains("/Sessions/Playing"))
    }

    @Test
    func closingWhileTheSubtitlesChangeNeverStartsTheVideoAgain() async throws {
        let media = mediaServer()
        let isClosed = Gate()
        let server = StubServer { request in
            try media.reply(request).held(by: request.url?.path == "/Sessions/Playing/Stopped" ? isClosed : nil)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        let change = Task { await controller.chooseSubtitles(track) }
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing/Stopped") })
        controller.stop()
        // Closing also reports where the video stopped, so both answers may leave now.
        isClosed.open()
        await change.value
        #expect(controller.player == nil)
        #expect(server.requestedPaths.filter { $0.hasSuffix("PlaybackInfo") }.count == 1)
    }

    @Test
    func closingBeforeTheVideoArrivesKeepsTheViewersPlace() async {
        let positions = StoppedPositions()
        let media = mediaServer()
        let server = StubServer { request in
            if request.url?.path == "/Sessions/Playing/Stopped" {
                positions.record(request)
            }
            return try media.reply(request)
        }
        let item = Self.episode(1).copy(userData: UserData(playbackPositionTicks: 100_000_000, played: false))
        let controller = makeController(server: server, queue: [item])
        await controller.prepare()
        controller.stop()
        #expect(await eventually { positions.all == [100_000_000] })
    }

    @Test
    func aProblemIsExplainedAndTryAgainRecovers() async {
        let attempts = Attempts()
        let working = mediaServer()
        let server = StubServer { request in
            request.url?.path.hasSuffix("PlaybackInfo") == true && attempts.next() == 1
                ? .init(status: 500)
                : try working.reply(request)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(controller.errorMessage != nil)
        #expect(controller.player == nil)

        await controller.prepare()
        #expect(controller.errorMessage == nil)
        #expect(controller.player != nil)
        controller.stop()
    }

    @Test
    func subtitlesThatCannotBeCorrectedAreLeftToTheServer() async {
        let requests = PlaybackRequests()
        let server = StubServer { request in
            guard request.url?.path.hasSuffix("PlaybackInfo") == true else {
                return .init(json: StubServer.items([]))
            }
            requests.record(request)
            // Nothing listens there, so the playlist can't be read.
            return .init(json: """
            {"MediaSources":[{
              "Id":"source","Container":"mkv","SupportsDirectPlay":false,"SupportsTranscoding":true,
              "TranscodingUrl":"http://127.0.0.1:9/master.m3u8","DefaultSubtitleStreamIndex":2,
              "MediaStreams":[{"Type":"Subtitle","Index":2,"Language":"spa"}]
            }]}
            """)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)], second: .milliseconds(200))
        await controller.prepare()
        #expect((controller.player?.currentItem?.asset as? AVURLAsset)?.url.scheme == "cinewisp-http")
        #expect(await eventually { controller.errorMessage != nil })

        await controller.prepare()
        #expect((controller.player?.currentItem?.asset as? AVURLAsset)?.url.scheme == "http")
        #expect(requests.containers.first == "mp4")
        #expect(requests.containers.last == "ts")
        controller.stop()
    }

    /// An original goes on with them. A stream has to open again, because it was made with the old numbers.
    @Test(arguments: [false, true])
    func foundSubtitlesAreAddedAndShown(isOriginal: Bool) async throws {
        let checks = Attempts()
        let server = StubServer { request in
            let path = request.url?.path ?? ""
            if path == "/Users/Me" {
                return .init(json: #"{"Policy":{"EnableSubtitleManagement":true}}"#)
            }
            if path.hasSuffix("RemoteSearch/Subtitles/fra") {
                return .init(json: #"[{"Id":"found","Name":"Found"}]"#)
            }
            // The server puts new subtitles first, and needs a moment to notice them.
            let isAdded = path == "/Items/episode-1" && checks.next() > 2
            let streams = isAdded ? """
            {"Type":"Subtitle","Index":0,"Language":"fra","IsTextSubtitleStream":true,"IsExternal":true},
            {"Type":"Audio","Index":2,"Language":"eng"},{"Type":"Audio","Index":3,"Language":"jpn"}
            """ : """
            {"Type":"Audio","Index":1,"Language":"eng"},{"Type":"Audio","Index":2,"Language":"jpn"}
            """
            if path == "/Items/episode-1" {
                return .init(json: #"{"MediaStreams":[\#(streams)]}"#)
            }
            return .init(json: """
            {"MediaSources":[{"Id":"source","Container":"mkv","SupportsDirectPlay":\(isOriginal),"SupportsTranscoding":true,
            "TranscodingUrl":"\(StubServer.silentAddress)/master.m3u8","DefaultAudioStreamIndex":2,"MediaStreams":[\(streams)]}],
            "Items":[],"TotalRecordCount":0}
            """)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(await eventually { controller.canFindSubtitles })
        #expect(controller.offersSubtitles)

        let match = try #require(try await controller.findSubtitles(in: "fra").first)
        let openings = server.requestedPaths.count { $0.hasSuffix("PlaybackInfo") }
        try await controller.addSubtitles(match, in: "fra")
        #expect(server.requestedPaths.contains("/Items/episode-1/RemoteSearch/Subtitles/found"))
        #expect(controller.selectedSubtitleIndex == 0)
        #expect(controller.selectedAudioIndex == 3)
        #expect(controller.drawnSubtitles.isRunning == isOriginal)
        #expect((server.requestedPaths.count { $0.hasSuffix("PlaybackInfo") } == openings) == isOriginal)
        #expect(controller.preferredSubtitleLanguage == "fra")
        controller.stop()
    }

    @Test(arguments: [("", 2), ("jpn", 1)])
    func startsInTheLanguageOfTheDeviceUnlessTheAccountHasOne(accountLanguage: String, playing: Int) async {
        let server = StubServer { request in
            if request.url?.path == "/Users/Me" {
                return .init(json: #"{"Configuration":{"AudioLanguagePreference":"\#(accountLanguage)"}}"#)
            }
            guard request.url?.path.hasSuffix("PlaybackInfo") == true else {
                return .init(json: StubServer.items([]))
            }
            let index = request.jsonBody?["AudioStreamIndex"] as? Int ?? 1
            return .init(json: """
            {"MediaSources":[{"Id":"source","Container":"mkv","SupportsDirectPlay":false,"SupportsTranscoding":true,
            "TranscodingUrl":"\(StubServer.silentAddress)/master.m3u8","DefaultAudioStreamIndex":\(index),"MediaStreams":[
            {"Type":"Audio","Index":1,"Language":"jpn"},{"Type":"Audio","Index":2,"Language":"spa"}]}]}
            """)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)], deviceLanguages: ["es-MX"])
        await controller.prepare()
        #expect(controller.selectedAudioIndex == playing)
        controller.stop()
    }

    @Test
    func offersTheNextEpisodeWhenOneEnds() async {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await controller.prepare()
        #expect(await eventually { controller.nextEpisode != nil })
        #expect(controller.autoplayEpisode == nil)

        endCurrentItem(of: controller)
        #expect(await eventually { controller.autoplayEpisode?.id == "episode-2" })
        controller.cancelAutoplay()
        #expect(controller.autoplayEpisode == nil)
        #expect(controller.shouldPromptForNextEpisode)

        await controller.playNextEpisode()
        #expect(controller.item.id == "episode-2")
        controller.stop()
    }

    @Test
    func aResumedVideoThatCannotBeReachedIsExplained() async {
        let item = Self.episode(1).copy(userData: UserData(playbackPositionTicks: 100_000_000, played: false))
        let controller = makeController(server: mediaServer(), queue: [item], second: .milliseconds(20))
        await controller.prepare()
        #expect(await eventually { controller.errorMessage != nil })
        #expect(!controller.isBuffering)
        controller.stop()
    }

    @Test
    func aVideoThatNeverArrivesOffersTryAgain() async {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)], second: .milliseconds(5))
        await controller.prepare()
        #expect(await eventually { controller.errorMessage != nil })
        #expect(!controller.isBuffering)
        controller.stop()
    }

    @Test
    func tryAgainNeverStartsTheNextVideoAtThePlaceOfTheLastOne() async {
        let answer = Gate()
        let media = mediaServer()
        let server = StubServer { request in
            try media.reply(request).held(by: request.url?.path.hasSuffix("episode-2/PlaybackInfo") == true ? answer : nil)
        }
        let next = Self.episode(2).copy(userData: UserData(playbackPositionTicks: 100_000_000, played: false))
        let controller = makeController(server: server, queue: [Self.episode(1), next])
        await controller.prepare()
        controller.currentPlaybackSeconds = 40
        let change = Task { await controller.playNext() }
        #expect(await eventually { answer.isReached })
        #expect(controller.currentPlaybackSeconds == 0)

        controller.showFailure(PlaybackProblem.tooSlow)
        answer.open()
        await change.value
        #expect(controller.player == nil)
        await controller.prepare()
        #expect(controller.item.id == "episode-2")
        #expect(controller.currentPlaybackSeconds == 10)
        controller.stop()
    }

    @Test
    func tryAgainLooksForTheServerFirst() async {
        let moved = mediaServer()
        let controller = makeController(
            server: StubServer { _ in .init(status: 500) },
            queue: [Self.episode(1)],
            findClient: { moved.client(for: StubServer.session(user: "ana")) }
        )
        await controller.prepare()
        #expect(controller.errorMessage != nil)
        #expect(moved.requestedPaths.isEmpty)
        await controller.prepare()
        #expect(controller.errorMessage == nil)
        #expect(controller.player != nil)
        controller.stop()
    }

    @Test
    func continuesWhereSomeoneStoppedOnAnotherDevice() async {
        let media = mediaServer()
        let server = StubServer { request in
            request.url?.path == "/UserItems/episode-1/UserData"
                ? .init(json: #"{"PlaybackPositionTicks":200000000}"#) : try media.reply(request)
        }
        let item = Self.episode(1).copy(userData: UserData(playbackPositionTicks: 100_000_000, played: false))
        let controller = makeController(server: server, queue: [item])
        await controller.prepare()
        #expect(controller.currentPlaybackSeconds == 20)
        controller.stop()
    }

    @Test
    func aServerThatDoesNotSayWhereSomeoneStoppedHardlyDelaysTheVideo() async {
        let media = mediaServer()
        let server = StubServer { request in
            request.url?.path.hasSuffix("UserData") == true ? .init(isSilent: true) : try media.reply(request)
        }
        let item = Self.episode(1).copy(userData: UserData(playbackPositionTicks: 100_000_000, played: false))
        let controller = makeController(server: server, queue: [item], second: .milliseconds(100))
        await controller.prepare()
        #expect(controller.errorMessage == nil)
        #expect(controller.playbackPlan?.startTimeTicks == 100_000_000)
        controller.stop()
    }

    @Test
    func songsAddedWhileMusicPlaysComeNext() async {
        let songs = (1...3).map { Self.item("song-\($0)", type: "Audio") }
        let controller = makeController(server: mediaServer(), queue: [songs[0]])
        await controller.prepare()
        #expect(!controller.canPlayNext)
        controller.addToQueue(Array(songs.dropFirst()))
        #expect(controller.canPlayNext)
        #expect(controller.playlist == songs)
        controller.stop()
    }

    @Test
    func startingOverIgnoresTheSavedPosition() async {
        let item = Self.episode(1).copy(userData: UserData(playbackPositionTicks: 100_000_000, played: false))
        let controller = makeController(server: mediaServer(), queue: [item], fromBeginning: true)
        await controller.prepare()
        #expect(controller.playbackPlan?.startTimeTicks == 0)
        #expect(controller.currentPlaybackSeconds == 0)
        controller.stop()
    }

    @Test
    func asksWhetherSomeoneIsWatchingAfterSeveralUnattendedEpisodes() async {
        let controller = makeController(server: endlessShow(), queue: [Self.episode(1)])
        await controller.prepare()
        for number in 1...PlaybackController.unattendedEpisodeLimit {
            #expect(!controller.asksIfStillWatching)
            #expect(await eventually { controller.nextEpisode?.id == "episode-\(number + 1)" })
            await controller.playNextEpisode(isUnattended: true)
        }
        #expect(controller.asksIfStillWatching)

        #expect(await eventually { controller.nextEpisode != nil })
        await controller.playNextEpisode()
        #expect(!controller.asksIfStillWatching)
        controller.stop()
    }

    @Test
    func touchingTheControlsShowsThatSomeoneIsWatching() async {
        let controller = makeController(server: endlessShow(), queue: [Self.episode(1)])
        await controller.prepare()
        for number in 1...PlaybackController.unattendedEpisodeLimit {
            #expect(await eventually { controller.nextEpisode?.id == "episode-\(number + 1)" })
            await controller.playNextEpisode(isUnattended: true)
        }
        #expect(controller.asksIfStillWatching)
        controller.skip(by: 10)
        #expect(!controller.asksIfStillWatching)
        controller.stop()
    }

    @Test
    func theSleepTimerPausesAndStopsTheCountdown() async {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)], minute: .milliseconds(20))
        await controller.prepare()
        #expect(await eventually { controller.nextEpisode != nil })
        endCurrentItem(of: controller)
        #expect(await eventually { controller.autoplayEpisode != nil })
        controller.setSleepTimer(.minutes(15))
        #expect(controller.sleepTimer == .minutes(15))
        #expect(await eventually { controller.sleepTimer == .off })
        #expect(controller.autoplayEpisode == nil)
        #expect(controller.player?.rate == 0)
        #expect(!controller.isPlaying)
        controller.stop()
    }

    @Test
    func turningTheSleepTimerOffKeepsPlaying() async {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)], minute: .milliseconds(20))
        await controller.prepare()
        #expect(await eventually { controller.nextEpisode != nil })
        endCurrentItem(of: controller)
        #expect(await eventually { controller.autoplayEpisode != nil })
        controller.setSleepTimer(.minutes(15))
        controller.setSleepTimer(.off)
        #expect(await stays(for: .milliseconds(600)) { controller.autoplayEpisode != nil })
        controller.stop()
    }

    @Test
    func theSleepTimerStopsAVideoThatIsStillGettingReady() async {
        let answer = Gate()
        let server = mediaServer(answersAfter: answer)
        let controller = makeController(server: server, queue: [Self.episode(1)], minute: .milliseconds(1))
        let preparation = Task { await controller.prepare() }
        #expect(await eventually { server.requestedPaths.contains { $0.hasSuffix("PlaybackInfo") } })
        controller.setSleepTimer(.minutes(15))
        #expect(await eventually { controller.sleepTimer == .off })
        answer.open()
        await preparation.value
        #expect(controller.player?.rate == 0)
        #expect(!controller.isPlaying)
        controller.stop()
    }

    @Test
    func sleepingAtTheEndStartsNothingElse() async {
        let show = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await show.prepare()
        #expect(await eventually { show.nextEpisode != nil })
        show.setSleepTimer(.endOfItem)
        endCurrentItem(of: show)
        #expect(await eventually { show.sleepTimer == .off })
        #expect(show.autoplayEpisode == nil)
        show.stop()

        let songs = (1...2).map { Self.item("song-\($0)", type: "Audio") }
        let music = makeController(server: mediaServer(), queue: songs)
        await music.prepare()
        music.setSleepTimer(.endOfItem)
        endCurrentItem(of: music)
        #expect(await eventually { music.sleepTimer == .off })
        #expect(music.item.id == "song-1")
        #expect(!music.isPlaying)
        music.stop()
    }

    @Test
    func repeatingAndShufflingMusic() async {
        let songs = (1...3).map { Self.item("song-\($0)", type: "Audio") }
        let controller = makeController(server: mediaServer(), queue: songs)
        await controller.prepare()
        controller.setRepeatMode(.one)
        endCurrentItem(of: controller)
        #expect(await stays(for: .milliseconds(200)) { controller.item.id == "song-1" })

        controller.setRepeatMode(.all)
        await controller.playMusicTrack(at: 2)
        #expect(controller.canPlayNext)
        endCurrentItem(of: controller)
        #expect(await eventually { controller.item.id == "song-1" && !controller.isAdvancingPlaylist })

        controller.setShuffled(true)
        #expect(controller.item.id == "song-1")
        #expect(Set(controller.playlist.map(\.id)) == Set(songs.map(\.id)))
        await controller.playNext()
        let playing = controller.item
        controller.setShuffled(false)
        #expect(controller.item == playing)
        #expect(controller.playlist == songs)
        controller.stop()
    }

    @Test
    func waitsForTheViewerWhenAutoplayIsOff() async {
        PlaybackPreferencesStore(defaults: defaults).update { $0.autoplaysNextEpisode = false }
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await controller.prepare()
        #expect(await eventually { controller.nextEpisode != nil })
        endCurrentItem(of: controller)
        #expect(await stays(for: .milliseconds(200)) { controller.autoplayEpisode == nil })
        #expect(controller.shouldPromptForNextEpisode)
        controller.stop()
    }

    @Test
    func musicMovesThroughItsQueueAndStopsAtTheEnd() async {
        let songs = (1...2).map { Self.item("song-\($0)", type: "Audio") }
        let controller = makeController(server: mediaServer(), queue: songs)
        await controller.prepare()
        #expect(controller.isMusic)
        endCurrentItem(of: controller)
        #expect(await eventually { controller.item.id == "song-2" && !controller.isAdvancingPlaylist })

        await controller.playMusicTrack(at: 0)
        #expect(controller.item.id == "song-1")
        await controller.playMusicTrack(at: 5)
        #expect(controller.item.id == "song-1")

        await controller.advancePlaylistIfNeeded()
        endCurrentItem(of: controller)
        #expect(await eventually { !controller.isPlaying })
        #expect(controller.item.id == "song-2")
        controller.stop()
    }

    @Test
    func remembersTheLanguagesPickedWhileWatching() async throws {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await controller.prepare()
        let plan = try #require(controller.playbackPlan)
        let spanish = try #require(plan.subtitleTracks.first { $0.language == "spa" })
        await controller.chooseSubtitles(spanish)
        #expect(controller.selectedSubtitleIndex == spanish.index)
        let store = PlaybackPreferencesStore(defaults: defaults)
        #expect(store.load().languages.subtitles == .language("spa"))

        await controller.chooseSubtitles(nil)
        #expect(controller.selectedSubtitleIndex == -1)
        #expect(store.load().languages.subtitles == .off)
        controller.stop()
    }

    @Test
    func skippingStaysInsideTheVideo() async {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await controller.prepare()
        #expect(controller.duration == 30)
        controller.skip(by: -10)
        #expect(controller.currentPlaybackSeconds == 0)
        controller.skip(by: 10)
        #expect(controller.currentPlaybackSeconds == 10)
        controller.skip(by: 100)
        #expect(controller.currentPlaybackSeconds == 30)
        controller.stop()
    }

    @Test
    func playingAFinishedVideoStartsItAgain() async {
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await controller.prepare()
        controller.seek(to: 30)
        if controller.isPlaying {
            controller.togglePlayback()
        }
        controller.togglePlayback()
        #expect(controller.currentPlaybackSeconds == 0)
        controller.stop()
    }

    @Test
    func previewsChangeWithinOnePictureSheetWithoutLoadingItAgain() async throws {
        // One sheet holds two moments side by side: red, then blue.
        let sheet = TestPicture.png(width: 20, height: 10, colors: [TestPicture.red, TestPicture.blue])
        let media = mediaServer()
        let server = StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("0.jpg") {
                return .init(data: sheet)
            }
            if request.url?.query()?.contains("Trickplay") == true {
                return .init(json: """
                {"Trickplay":{"source":{"320":{"Width":10,"Height":10,"TileWidth":2,"TileHeight":1,\
                "ThumbnailCount":2,"Interval":10000}}}}
                """)
            }
            return try media.reply(request)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(await eventually { controller.playbackContext.trickplay != nil })
        await controller.loadPreview(at: 0)
        #expect(TestPicture.isMostly(TestPicture.red, controller.previewImage))
        await controller.loadPreview(at: 15)
        #expect(TestPicture.isMostly(TestPicture.blue, controller.previewImage))
        #expect(server.requestedPaths.filter { $0.hasSuffix("0.jpg") }.count == 1)
        controller.stop()
    }

    private func makeController(
        server: StubServer,
        queue: [JellyfinItem],
        fromBeginning: Bool = false,
        minute: Duration = .seconds(60),
        second: Duration = .seconds(1),
        deviceLanguages: [String] = [],
        findClient: @escaping @MainActor () async -> JellyfinClient? = { nil }
    ) -> PlaybackController {
        PlaybackController(
            client: server.client(for: StubServer.session(user: "ana", address: StubServer.silentAddress)),
            item: queue[0],
            queue: queue,
            fromBeginning: fromBeginning,
            preferencesStore: PlaybackPreferencesStore(defaults: defaults),
            copyStore: VideoCopyStore(defaults: defaults),
            minute: minute,
            second: second,
            subtitleCheckPause: .milliseconds(10),
            deviceLanguages: deviceLanguages,
            findClient: findClient,
            handleFailure: { UserFacingError.message(for: $0) }
        )
    }

    private func endCurrentItem(of controller: PlaybackController) {
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: controller.player?.currentItem)
    }

    /// Every episode is followed by another one.
    private func endlessShow() -> StubServer {
        let media = mediaServer()
        return StubServer { request in
            guard let url = request.url, url.path.hasSuffix("Episodes"),
                  let start = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name == "startItemId" })?.value,
                  let number = Int(start.dropFirst("episode-".count)) else {
                return try media.reply(request)
            }
            return .init(json: """
            {"Items":[
              {"Id":"\(start)","Name":"\(start)","Type":"Episode","SeriesId":"series"},
              {"Id":"episode-\(number + 1)","Name":"Next","Type":"Episode","SeriesId":"series","RunTimeTicks":300000000}
            ],"TotalRecordCount":2}
            """)
        }
    }

    private func mediaServer(answersAfter gate: Gate? = nil) -> StubServer {
        StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("PlaybackInfo") {
                return .init(json: """
                {"PlaySessionId":"play","MediaSources":[{
                  "Id":"source","Container":"mp4","SupportsDirectPlay":true,
                  "MediaStreams":[
                    {"Type":"Audio","Index":1,"Language":"eng","IsDefault":true},
                    {"Type":"Subtitle","Index":2,"Language":"spa"}
                  ]
                }]}
                """).held(by: gate)
            }
            if path.hasSuffix("Episodes") {
                return .init(json: StubServer.items(["episode-1", "episode-2"], type: "Episode"))
            }
            return .init(json: StubServer.items([]))
        }
    }

    private static func episode(_ number: Int) -> JellyfinItem {
        item("episode-\(number)", type: "Episode")
    }

    private static func item(_ id: String, type: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil, seriesID: "series",
            // Short enough that the end is always near.
            runTimeTicks: 300_000_000, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }
}

/// Where the server was told that playback stopped.
private final class StoppedPositions: @unchecked Sendable {
    private let lock = NSLock()
    private var ticks: [Int64] = []

    var all: [Int64] { lock.withLock { ticks } }

    func record(_ request: URLRequest) {
        guard let position = request.jsonBody?["PositionTicks"] as? NSNumber else { return }
        lock.withLock { ticks.append(position.int64Value) }
    }
}

private final class Attempts: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}

/// The kinds of stream the server was asked for.
private final class PlaybackRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var requested: [String] = []

    var containers: [String] { lock.withLock { requested } }

    func record(_ request: URLRequest) {
        guard let profile = request.jsonBody?["DeviceProfile"] as? [String: Any],
              let streams = profile["TranscodingProfiles"] as? [[String: Any]],
              let container = streams.first?["Container"] as? String else { return }
        lock.withLock { requested.append(container) }
    }
}
