import AVFoundation
@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Choices made while a video plays. The library starts over each time a video opens, so only what truly needs another
/// stream may open it again.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct TrackChoiceTests {
    // MARK: A stream holds every text subtitle

    @Test
    func subtitlesOfAStreamChangeWhileItPlays() async throws {
        let theater = try await Theater(.stream)
        let controller = theater.controller
        let player = try #require(controller.player)
        let tracks = try #require(controller.playbackPlan).subtitleTracks
        #expect(await theater.shownPosition() == nil)
        #expect(!controller.canMoveSubtitles)

        // Two of them have the same language, so only their order tells them apart.
        for (position, index) in [(2, 5), (0, 3), (1, 4)] {
            await controller.chooseSubtitles(try #require(tracks.first { $0.index == index }))
            #expect(await theater.shownPosition() == position)
            #expect(controller.selectedSubtitleIndex == index)
            #expect(controller.playbackPlan?.selectedSubtitleIndex == index)
            #expect(controller.canMoveSubtitles)
        }
        await controller.chooseSubtitles(nil)
        #expect(await theater.shownPosition() == nil)
        #expect(controller.selectedSubtitleIndex == -1)
        #expect(controller.player === player)
        #expect(theater.openings == 1)
        #expect(theater.stops == 0)
        controller.stop()
    }

    @Test
    func subtitlesOfAStreamMoveWithoutOpeningItAgain() async throws {
        let theater = try await Theater(.stream)
        let controller = theater.controller
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        await controller.chooseSubtitles(track)
        await controller.updateSubtitleDelay(2)
        // The player can't move its own, so the app draws the same words instead.
        #expect(controller.drawnSubtitles.isRunning)
        #expect(await theater.shownPosition() == nil)
        await controller.updateSubtitleDelay(-1)
        #expect(controller.canMoveSubtitles)
        #expect(theater.wordRequests == 1)

        // The next ones start on time, shown by the player again.
        await controller.chooseSubtitles(track)
        #expect(!controller.drawnSubtitles.isRunning)
        #expect(controller.subtitleDelay == 0)
        #expect(await theater.shownPosition() == 0)
        #expect(theater.openings == 1)
        controller.stop()
    }

    /// The library draws them into the picture.
    @Test
    func subtitlesMadeOfPicturesNeedAnotherStream() async throws {
        let theater = try await Theater(.stream)
        let controller = theater.controller
        let pictures = try #require(controller.playbackPlan?.subtitleTracks.first { !$0.isText })
        await controller.chooseSubtitles(pictures)
        #expect(theater.openings == 2)
        #expect(controller.selectedSubtitleIndex == pictures.index)
        await controller.chooseSubtitles(nil)
        #expect(theater.openings == 3)
        #expect(controller.selectedSubtitleIndex == -1)
        controller.stop()
    }

    // MARK: An original goes on as it is

    @Test
    func theAppDrawsTheSubtitlesOfAnOriginal() async throws {
        let theater = try await Theater(.original)
        let controller = theater.controller
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        await controller.chooseSubtitles(track)
        #expect(controller.drawnSubtitles.isAvailable)
        #expect(controller.canMoveSubtitles)
        await controller.updateSubtitleDelay(1)
        #expect(theater.wordRequests == 1)
        await controller.chooseSubtitles(nil)
        #expect(!controller.drawnSubtitles.isRunning)
        #expect(theater.openings == 1)
        #expect(theater.stops == 0)
        controller.stop()
    }

    @Test
    func wordsThatCannotBeReadComeFromAnotherStream() async throws {
        let theater = try await Theater(.original, hasWords: false)
        let controller = theater.controller
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        await controller.chooseSubtitles(track)
        #expect(!controller.drawnSubtitles.isRunning)
        #expect(theater.openings == 2)
        controller.stop()
    }

    @Test
    func onlyTheLastChoiceCounts() async throws {
        let gate = Gate()
        let theater = try await Theater(.original, hasWords: false, wordsAfter: gate)
        let controller = theater.controller
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        let first = Task { await controller.chooseSubtitles(track) }
        #expect(await eventually { theater.wordRequests == 1 })
        await controller.chooseSubtitles(nil)
        gate.open()
        await first.value
        #expect(controller.selectedSubtitleIndex == -1)
        #expect(!controller.drawnSubtitles.isRunning)
        #expect(theater.openings == 1)
        controller.stop()
    }

    /// What the app draws stays on this device.
    @Test
    func subtitlesFollowTheVideoToATV() async throws {
        let theater = try await Theater(.original)
        let controller = theater.controller
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        await controller.chooseSubtitles(track)
        await controller.movedToAnotherScreen(true)
        #expect(!controller.drawnSubtitles.isRunning)
        #expect(controller.selectedSubtitleIndex == track.index)
        #expect(theater.openings == 2)
        controller.stop()
    }

    @Test
    func theLanguageOfAnOriginalChangesWhileItPlays() async throws {
        let theater = try await Theater(.original)
        let controller = theater.controller
        let player = try #require(controller.player)
        let tracks = try #require(controller.playbackPlan).audioTracks
        await controller.chooseAudio(tracks[1])
        #expect(try await theater.heardPosition() == 1)
        #expect(controller.selectedAudioIndex == tracks[1].index)
        #expect(controller.playbackPlan?.selectedAudioIndex == tracks[1].index)
        await controller.chooseAudio(tracks[0])
        #expect(try await theater.heardPosition() == 0)
        // It's already playing.
        await controller.chooseAudio(tracks[0])
        #expect(controller.player === player)
        #expect(theater.openings == 1)
        controller.stop()
    }

    // MARK: Quality

    @Test
    func onlyAnotherPictureOpensTheVideoAgain() async throws {
        let theater = try await Theater(.stream)
        let controller = theater.controller
        try #require(controller.maxBitrate == VideoQuality.unlimitedBitrate)
        // Both ask for the best on this connection.
        await controller.updateVideoQuality(.best)
        #expect(controller.videoQuality == .best)
        #expect(theater.openings == 1)
        await controller.updateVideoQuality(.saveData)
        #expect(theater.openings == 2)
        await controller.updateVideoQuality(.automatic)
        #expect(theater.openings == 3)
        controller.stop()
    }

    /// The library already sends all there is.
    @Test
    func anOriginalCannotGetBetter() async throws {
        let theater = try await Theater(.original)
        let controller = theater.controller
        await controller.updateVideoQuality(.saveData)
        #expect(theater.openings == 2)
        await controller.updateVideoQuality(.best)
        #expect(controller.videoQuality == .best)
        #expect(theater.openings == 2)
        controller.stop()
    }

    // MARK: Waiting

    /// It used to blame the connection.
    @Test
    func openingAgainIsNotCalledASlowConnection() async throws {
        let theater = try await Theater(.silentStream)
        let controller = theater.controller
        controller.hasPlayed = true
        controller.isOpening = false
        let other = try #require(controller.playbackPlan?.audioTracks.last)
        await controller.chooseAudio(other)
        #expect(theater.openings == 2)
        #expect(await eventually { controller.waiting.wait != nil })
        #expect(controller.waiting.wait == .opening)
        controller.stop()
    }

    /// The server throws a converted video away when it hears nothing for a minute.
    @Test
    func aPausedVideoIsKeptReady() async throws {
        let theater = try await Theater(.silentStream, minute: .milliseconds(200))
        let controller = theater.controller
        #expect(theater.pauseReports == 0)
        controller.togglePlayback()
        #expect(await eventually { theater.pauseReports >= 2 })
        controller.togglePlayback()
        #expect(await eventually { controller.pauseReports == nil })
        controller.togglePlayback()
        controller.stop()
        #expect(controller.pauseReports == nil)
    }
}

/// A library with one movie, sent in different ways.
@MainActor
private final class Theater {
    enum Source {
        case original, stream
        /// Nothing of it ever arrives.
        case silentStream
    }

    let controller: PlaybackController
    private let library: StubServer
    private let media: VideoServer
    private let reports: Reports

    var openings: Int { library.requestedPaths.count { $0.hasSuffix("PlaybackInfo") } }
    var stops: Int { library.requestedPaths.count { $0.hasSuffix("Playing/Stopped") } }
    var wordRequests: Int { library.requestedPaths.count { $0.hasSuffix(".vtt") } }
    var pauseReports: Int { reports.paused }

    private nonisolated static let subtitles = """
    {"Type":"Subtitle","Index":3,"Language":"eng","IsTextSubtitleStream":true},
    {"Type":"Subtitle","Index":4,"Language":"spa","IsTextSubtitleStream":true},
    {"Type":"Subtitle","Index":5,"Language":"eng","Title":"With sounds","IsTextSubtitleStream":true},
    {"Type":"Subtitle","Index":6,"Language":"fra","IsTextSubtitleStream":false}
    """

    init(_ source: Source, hasWords: Bool = true, wordsAfter gate: Gate? = nil, minute: Duration = .seconds(60)) async throws {
        let lists = [(3, "eng", "English"), (4, "spa", "Spanish"), (5, "eng", "With sounds")].map { index, language, name in
            """
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="\(name)",DEFAULT=NO,FORCED=NO,AUTOSELECT=YES,\
            URI="words\(index).m3u8",LANGUAGE="\(language)"
            """
        }
        let listOfStreams = """
        #EXTM3U
        \(lists.joined(separator: "\n"))
        #EXT-X-STREAM-INF:BANDWIDTH=100000,CODECS="avc1.42C00A",RESOLUTION=64x64,SUBTITLES="subs"
        main.m3u8

        """
        let media = try await VideoServer(
            video: try await TestVideo.shared.value,
            pages: ["/master.m3u8": Data(listOfStreams.utf8), "/Videos/movie/stream": try await TestVideo.twoLanguages.value],
            trouble: { _ in source == .silentStream ? .silence : .none }
        )
        self.media = media
        let reports = Reports()
        self.reports = reports
        let address = media.address("/master.m3u8")
        let library = StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix(".vtt") {
                let reply = hasWords ? StubServer.Reply(json: "WEBVTT\n\n00:00.000 --> 00:10.000\nHello") : .init(status: 500)
                return reply.held(by: gate)
            }
            if path.hasSuffix("Playing/Progress") {
                reports.record(request)
            }
            guard path.hasSuffix("PlaybackInfo") else { return .init(json: StubServer.items([])) }
            return .init(json: """
            {"PlaySessionId":"play","MediaSources":[{
              "Id":"source","Container":"mp4","SupportsDirectPlay":\(source == .original),"SupportsTranscoding":true,
              "TranscodingUrl":"\(address)?SegmentContainer=mp4&TranscodeReasons=ContainerNotSupported","DefaultAudioStreamIndex":1,"MediaStreams":[
                {"Type":"Audio","Index":1,"Language":"eng","IsDefault":true},{"Type":"Audio","Index":2,"Language":"fra"},
                \(Self.subtitles)
              ]
            }]}
            """)
        }
        self.library = library
        let defaults = UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)") ?? .standard
        let preferences = PlaybackPreferencesStore(defaults: defaults)
        preferences.update { $0.languages.subtitles = .off }
        controller = PlaybackController(
            client: library.client(for: StubServer.session(user: "ana", address: media.address(""))),
            item: JellyfinItem(
                id: "movie", name: "Movie", type: "Movie", overview: nil, productionYear: nil, seriesID: nil,
                runTimeTicks: 80_000_000, imageTags: nil, backdropImageTags: nil, userData: nil
            ),
            preferencesStore: preferences,
            copyStore: VideoCopyStore(defaults: defaults),
            minute: minute,
            second: .milliseconds(200),
            deviceLanguages: [],
            presentableMessage: { UserFacingError.message(for: $0) }
        )
        await controller.prepare()
    }

    deinit { media.stop() }

    /// Which of the subtitles the player shows, counted from the first.
    func shownPosition() async -> Int? {
        guard let item = controller.player?.currentItem,
              let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
              let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return nil }
        return group.options.firstIndex(of: option)
    }

    func heardPosition() async throws -> Int? {
        let item = try #require(controller.player?.currentItem)
        let group = try #require(try await item.asset.loadMediaSelectionGroup(for: .audible))
        try #require(group.options.count == 2)
        return item.currentMediaSelection.selectedMediaOption(in: group).flatMap(group.options.firstIndex)
    }
}

/// What the server hears about a paused video.
private final class Reports: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var paused: Int { lock.withLock { count } }

    func record(_ request: URLRequest) {
        guard request.jsonBody?["IsPaused"] as? Bool == true else { return }
        lock.withLock { count += 1 }
    }
}
