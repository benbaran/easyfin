// The system only plays a video in parts when a window shows it, and the Mac tests open none.
#if os(iOS)
import AVFoundation
@testable import Cinewisp
@testable import CinewispCore
import Foundation
import os
import Testing
import UIKit

/// Plays real videos over a real connection that goes wrong in every way we know of. Whatever happens, the viewer
/// must see the video go on, or read why it doesn't. A Play button without an explanation is always a mistake.
@MainActor
@Suite(.timeLimit(.minutes(10)), .fewTroubledVideosAtOnce)
struct PlaybackTroubleTests {
    typealias Trouble = VideoServer.Trouble

    /// Where the library sends the video from.
    enum Source: Sendable {
        case file
        /// Many small parts, made by repackaging the file.
        case parts
        /// The same, with a new picture.
        case converted
    }

    struct Situation: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let source: Source
        let trouble: @Sendable (String) -> Trouble

        init(_ name: String, _ source: Source, _ trouble: @escaping @Sendable (String) -> Trouble) {
            testDescription = name
            self.source = source
            self.trouble = trouble
        }
    }

    // MARK: Goes on by itself

    @Test(arguments: [
        Situation("a healthy file", .file) { _ in .none },
        Situation("healthy parts", .parts) { _ in .none },
        Situation("a slow connection", .file) { _ in .bytesPerSecond(4_000) },
        Situation("parts that arrive late", .parts) { _ in .delay(0.6) },
        Situation("one missing part", .parts) { $0 == "/part4.m4s" ? .status(404) : .none }
    ])
    func smallTroubleNeedsNoHelp(situation: Situation) async throws {
        let theater = try await Theater(situation)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        #expect(theater.conversions == 0)
        theater.close()
    }

    @Test(arguments: [
        Situation("a file the library lost", .file) { _ in .status(404) },
        Situation("a file the library can't read", .file) { _ in .status(500) },
        Situation("a file the library won't send", .file) { _ in .status(403) },
        Situation("a file Apple's player can't read", .file) { _ in .nonsense },
        Situation("a file that breaks off", .file) { _ in .cutOff(0.5) },
        Situation("no list of parts", .parts) { $0 == VideoServer.playlistPath ? .status(500) : .none },
        Situation("no beginning", .parts) { $0.hasPrefix("/part") ? .status(500) : .none },
        Situation("errors halfway", .parts) { Self.isLate($0) ? .status(500) : .none },
        Situation("missing parts halfway", .parts) { Self.isLate($0) ? .status(404) : .none },
        Situation("damaged parts halfway", .parts) { Self.isLate($0) ? .nonsense : .none },
        Situation("silence halfway", .parts) { Self.isLate($0) ? .silence : .none }
    ])
    func convertsWhatCannotPlay(situation: Situation) async throws {
        let theater = try await Theater(situation)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        #expect(theater.conversions > 0)
        theater.close()
    }

    @Test
    func continuesWhenTheLibraryRestarts() async throws {
        let theater = try await Theater(Situation("restart", .parts) { Self.isLate($0) ? .delay(0.4) : .none }, canConvert: false)
        #expect(await theater.eventuallyWithinAMinute { theater.controller.hasPlayed }, theater.situationNow)
        theater.media.stop()
        #expect(await theater.eventuallyWithinAMinute { theater.controller.waiting.wait != nil }, theater.situationNow)
        try await theater.media.start()
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func continuesAfterAPhoneCall() async throws {
        let theater = try await Theater(Situation("call", .file) { _ in .none })
        #expect(await theater.eventuallyWithinAMinute { theater.controller.hasPlayed }, theater.situationNow)
        // The system pauses the player itself.
        theater.controller.player?.pause()
        theater.announceCall(.began)
        #expect(await theater.eventuallyWithinAMinute { !theater.controller.isPlaying }, theater.situationNow)
        theater.announceCall(.ended)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func staysPausedAfterAPhoneCallIfItWasPausedBefore() async throws {
        let theater = try await Theater(Situation("call", .file) { _ in .none })
        #expect(await theater.eventuallyWithinAMinute { theater.controller.hasPlayed }, theater.situationNow)
        theater.controller.togglePlayback()
        try await Task.sleep(for: .seconds(1.2))
        theater.announceCall(.began)
        theater.announceCall(.ended)
        #expect(await stays(for: .milliseconds(200)) { !theater.controller.isPlaying })
        theater.close()
    }

    @Test
    func opensAgainWhenTheSystemsPlayerRestarts() async throws {
        let theater = try await Theater(Situation("reset", .file) { _ in .none })
        #expect(await theater.eventuallyWithinAMinute { theater.controller.hasPlayed }, theater.situationNow)
        let first = theater.controller.player
        theater.audioEvents.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        #expect(await theater.eventuallyWithinAMinute { theater.controller.player != nil && theater.controller.player !== first }, theater.situationNow)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func aPictureThatNeverShowsIsConverted() async throws {
        let theater = try await Theater(Situation("black picture", .file) { _ in .none })
        theater.controller.hasPicture = { false }
        #expect(await theater.eventuallyWithinAMinute { theater.controller.playbackPlan?.isConverted == true }, theater.situationNow)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    /// The system may give up on each request and log an error, but the library only needs longer.
    @Test
    func aSlowConversionIsLeftAlone() async throws {
        let start = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        let theater = try await Theater(Situation("slow conversion", .converted) {
            guard $0 != VideoServer.playlistPath else { return .none }
            let passed = start.withLock { start in
                let first = start ?? .now
                start = first
                return (ContinuousClock.now - first) / .seconds(1)
            }
            return passed < 7.5 ? .delay(7.5 - passed) : .none
        })
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        #expect(theater.conversions == 0)
        #expect(theater.media.requestedPaths.count { $0 == VideoServer.playlistPath } == 1)
        theater.close()
    }

    /// Asked for the opening first, a real library converts the beginning of the video, only to throw it away.
    @Test
    func aResumedConversionStartsOnceAtItsPlace() async throws {
        let start = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        let theater = try await Theater(Situation("resumed", .converted) { path in
            guard path.hasPrefix("/part") else { return .none }
            let isFirst = start.withLock { start in
                defer { start = start ?? .now }
                return start == nil
            }
            return isFirst ? .delay(0.5) : .none
        }, resumesAt: 4)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        #expect(theater.conversions == 0)
        let asked = theater.media.requestedPaths.filter { $0 != VideoServer.playlistPath }
        #expect(asked.first == "/part4.m4s")
        let opening = try #require(asked.firstIndex(of: "/opening.mp4"))
        #expect(asked[..<opening].allSatisfy { $0 == "/part4.m4s" })
        #expect(!asked.contains("/part0.m4s"))
        theater.close()
    }

    @Test
    func closingAResumedConversionAsksForNothingMore() async throws {
        let theater = try await Theater(
            Situation("resumed and closed", .converted) { $0.hasPrefix("/part") ? .delay(0.5) : .none }, resumesAt: 4
        )
        #expect(await eventually { theater.media.requestedPaths.contains("/part4.m4s") })
        theater.controller.stop()
        #expect(await stays(for: .seconds(1)) { !theater.media.requestedPaths.contains("/opening.mp4") })
        theater.close()
    }

    /// The screen can hold on to the player for a moment. A library would start converting again for nobody.
    @Test
    func aClosedVideoStopsLoadingAtOnce() async throws {
        let theater = try await Theater(Situation("closed", .converted) { $0.hasPrefix("/part") ? .delay(0.3) : .none }, speed: 1)
        #expect(await theater.eventuallyWithinAMinute { theater.controller.hasPlayed }, theater.situationNow)
        let player = theater.controller.player
        theater.controller.stop()
        try await Task.sleep(for: .milliseconds(100))
        let requests = theater.media.requestedPaths.count
        #expect(await stays(for: .seconds(1)) { theater.media.requestedPaths.count == requests })
        #expect(player?.currentItem == nil)
        theater.close()
    }

    @Test
    func picturesForDraggingAreReadyOnceTheVideoIs() async throws {
        // Pictures load one after another while the video plays, so it has to last long enough on a busy computer.
        let theater = try await Theater(Situation("previews", .file) { _ in .none }, speed: 0.25, hasPreviews: true)
        #expect(await theater.eventuallyWithinAMinute { theater.requestedPreviews == 4 }, theater.situationNow)
        await theater.controller.loadPreview(at: 7)
        // The last one may still be on its way. It appears as soon as it arrives.
        #expect(await theater.eventuallyWithinAMinute { theater.controller.previewImage != nil }, theater.situationNow)
        #expect(theater.requestedPreviews == 4)
        theater.controller.updatePlaybackSpeed(2)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func picturesForDraggingWaitForTheVideo() async throws {
        let theater = try await Theater(Situation("previews", .file) { _ in .silence }, hasPreviews: true)
        #expect(await eventually { theater.controller.playbackContext.trickplay != nil })
        #expect(await stays(for: .seconds(2)) { theater.requestedPreviews == 0 })
        theater.close()
    }

    // MARK: AirPlay

    /// Another try or a conversion can't help, and a conversion of a whole film takes long.
    @Test(arguments: [
        Situation("the original, refused by a TV", .file) { _ in .none },
        Situation("a conversion, refused by a TV", .converted) { _ in .none }
    ])
    func aTVThatCannotPlayTheVideoIsExplained(situation: Situation) async throws {
        let theater = try await Theater(situation, speed: 1)
        let controller = theater.controller
        #expect(await theater.eventuallyWithinAMinute { controller.hasPlayed }, theater.situationNow)
        let conversions = theater.conversions
        controller.handlePlaybackFailure(AVError(.externalPlaybackNotSupportedForAsset))
        #expect(controller.problem == .otherScreen)
        #expect(controller.errorMessage == PlaybackProblem.otherScreen.errorDescription)
        #expect(theater.conversions == conversions)
        theater.close()
    }

    /// A video that starts on a TV never shows a picture here. Cinewisp used to convert it after five seconds.
    @Test
    func aVideoOnATVIsVisible() async throws {
        let player = TVPlayer()
        let picture = VideoPicture()
        picture.show(player)
        #expect(!picture.isVisible)
        player.isOnTV = true
        #expect(picture.isVisible)
        player.isOnTV = false
        #expect(!picture.isVisible)
    }

    @Test
    func aMacSuggestsAnotherWayToTheTV() {
        #expect(PlaybackProblem.otherScreenMessage(isOnMac: true).contains("Screen Mirroring"))
        #expect(!PlaybackProblem.otherScreenMessage(isOnMac: false).contains("Screen Mirroring"))
    }

    // MARK: Explains itself

    @Test(arguments: [
        (Situation("a file that never comes", .file) { _ in .silence }, PlaybackProblem.tooSlow, "couldn't start"),
        (Situation("nonsense, even converted", .file) { _ in .nonsense }, .conversionFailed, "couldn't start"),
        (Situation("a conversion that never starts", .converted) { _ in .silence }, .conversionTooSlow, "couldn't start"),
        (Situation("a conversion that fails", .converted) { $0.hasPrefix("/part") ? .status(500) : .none },
         .conversionFailed, "couldn't start"),
        (Situation("a conversion that fails halfway", .converted) { Self.isLate($0) ? .status(500) : .none },
         .conversionFailed, "stopped"),
        (Situation("missing parts, even converted", .parts) { Self.isLate($0) ? .status(404) : .none }, .partMissing, "stopped"),
        (Situation("an incomplete file", .parts) { Self.isLate($0) ? .empty : .none }, .endMissing, "stopped")
    ])
    func saysWhatWentWrong(situation: Situation, problem: PlaybackProblem, title: String) async throws {
        let theater = try await Theater(situation, canConvert: false, givesUp: [.tooSlow, .conversionTooSlow].contains(problem))
        #expect(await theater.eventuallyWithinAMinute { theater.controller.errorMessage != nil }, theater.situationNow)
        // Whether anything follows is only known a moment later.
        #expect(await eventually { theater.controller.problem == problem }, theater.situationNow)
        #expect(theater.controller.errorMessage == problem.errorDescription)
        #expect(theater.controller.errorTitle.hasSuffix(title))
        #expect(theater.controller.waiting.wait == nil)
        #expect(!theater.sawUnexplainedPause)

        // The library works again, so the button does what it says, from the same moment.
        theater.media.change { _ in .none }
        await theater.controller.prepare()
        #expect(theater.controller.errorMessage == nil)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func aResumedConversionThatFailsIsExplained() async throws {
        let theater = try await Theater(
            Situation("resumed failure", .converted) { $0.hasPrefix("/part") ? .status(500) : .none }, canConvert: false, resumesAt: 4
        )
        #expect(await theater.eventuallyWithinAMinute { theater.controller.errorMessage != nil }, theater.situationNow)
        #expect(theater.controller.problem == .conversionFailed)
        #expect(!theater.sawUnexplainedPause)
        theater.media.change { _ in .none }
        await theater.controller.prepare()
        #expect(theater.controller.playbackPlan?.startTimeTicks == 40_000_000)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func explainsALongConversionAndOffersLowerQuality() async throws {
        let theater = try await Theater(Situation("slow conversion", .converted) { $0.hasPrefix("/part") ? .silence : .none })
        let controller = theater.controller
        #expect(await theater.eventuallyWithinAMinute { controller.waiting.wait == .converting }, theater.situationNow)
        #expect(await theater.eventuallyWithinAMinute { controller.offersLowerQuality }, theater.situationNow)
        theater.media.change { _ in .none }
        await controller.lowerQuality()
        #expect(controller.videoQuality == .saveData)
        #expect(!controller.offersLowerQuality)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        // The usual choice stays as it was.
        #expect(theater.preferences.load().videoQuality == .automatic)
        theater.close()
    }

    @Test
    func aLibraryThatDoesNotAnswerIsNamed() async throws {
        let theater = try await Theater(
            Situation("no answer", .converted) { $0.hasPrefix("/part") ? .silence : .none }, answersOtherQuestions: false
        )
        #expect(
            await theater.eventuallyWithinAMinute { theater.controller.waiting.wait == .unreachable },
            theater.situationNow
        )
        theater.close()
    }

    @Test
    func waitsForAsLongAsTheDeviceIsOffline() async throws {
        let theater = try await Theater(Situation("offline", .parts) { $0.hasPrefix("/part") ? .silence : .none }, isOffline: true)
        #expect(await theater.eventuallyWithinAMinute { theater.controller.waiting.wait == .offline }, theater.situationNow)
        #expect(await stays(for: Theater.second * 60) { theater.controller.errorMessage == nil })
        theater.close()
    }

    @Test
    func skippingAheadLeavesADamagedPartBehind() async throws {
        let theater = try await Theater(
            Situation("damage", .parts) { Self.isLate($0) ? .status(404) : .none }, canConvert: false
        )
        #expect(
            await theater.eventuallyWithinAMinute { theater.controller.problem == .partMissing },
            theater.situationNow
        )
        theater.media.change { _ in .none }
        await theater.controller.skipAhead()
        // Never past the end, however short the rest is.
        #expect(theater.controller.playbackPlan?.startTimeTicks == 30_000_000)
        #expect(await theater.playsToTheEnd(), theater.situationNow)
        theater.close()
    }

    @Test
    func aVideoThatBreaksOffDoesNotMoveOnToTheNextInThePlaylist() async throws {
        let theater = try await Theater(
            Situation("playlist", .parts) { Self.isLate($0) ? .status(404) : .none }, canConvert: false, hasNextInPlaylist: true
        )
        #expect(
            await theater.eventuallyWithinAMinute { theater.controller.problem == .partMissing },
            theater.situationNow
        )
        #expect(theater.controller.item.id == "movie")
        theater.close()
    }

    /// The system can end the app without a word, so the place is saved while the video plays.
    @Test
    func aDownloadsPlaceIsSavedBeforeTheVideoIsClosed() async throws {
        let shelf = try await Shelf()
        let defaults = MemoryDefaults()
        let controller = PlaybackController(
            client: StubServer { _ in .init(failure: URLError(.notConnectedToInternet)) }.client(for: StubServer.session(user: "ana")),
            item: shelf.item,
            preferencesStore: PlaybackPreferencesStore(defaults: defaults),
            copyStore: VideoCopyStore(defaults: defaults),
            localVideos: shelf,
            handleFailure: { UserFacingError.message(for: $0) }
        )
        await controller.prepare()
        #expect(await eventually { controller.hasPlayed && controller.currentPlaybackSeconds >= 1 })
        controller.togglePlayback()
        #expect(await eventually { shelf.places.contains { $0 >= 1 } })
        controller.stop()
    }

    @Test
    func closingStopsEveryAttempt() async throws {
        let theater = try await Theater(Situation("close", .file) { _ in .nonsense }, canConvert: false)
        #expect(await theater.eventuallyWithinAMinute { theater.controller.isReconnecting }, theater.situationNow)
        theater.controller.stop()
        // What was already on its way still arrives.
        try await Task.sleep(for: .milliseconds(500))
        let requests = theater.media.requestedPaths.count
        #expect(await stays(for: .milliseconds(500)) { theater.media.requestedPaths.count == requests })
        #expect(theater.controller.player == nil)
        #expect(theater.controller.waiting.wait == nil)
        theater.close()
    }

    /// The parts after the video has played for a few seconds.
    private nonisolated static func isLate(_ path: String) -> Bool {
        path.hasPrefix("/part") && (Int(path.dropFirst(5).prefix { $0.isNumber }) ?? 0) >= 3
    }
}

@MainActor
@Suite(.timeLimit(.minutes(10)))
struct PlaybackWaitMonitorTests {
    /// The system waits until the rest arrives quickly enough, which a slow library never manages.
    @Test(arguments: [(ready: 12.0, isRest: false, plays: true), (ready: 4.0, isRest: false, plays: false), (ready: 4.0, isRest: true, plays: true)])
    func playsWhatIsReadyAfterAWhile(ready: Double, isRest: Bool, plays: Bool) async {
        let monitor = PlaybackWaitMonitor(second: .milliseconds(10), patience: 45) { false }
        var received = 0.0
        var troubles: [PlaybackWaitMonitor.Trouble] = []
        monitor.begin {
            received += 1
            return .init(hasPlayed: true, isConverting: true, received: received, ready: ready, isRestReady: isRest)
        } isLibraryAnswering: {
            true
        } onTrouble: {
            troubles.append($0)
        }
        #expect(await eventually { received > 15 })
        #expect(troubles.isEmpty)
        #expect(await eventually { received > 40 })
        #expect(troubles.contains(.heldBack) == plays)
        monitor.end()
    }
}

/// One downloaded video, and every place that was saved for it.
@MainActor
private final class Shelf: LocalVideos {
    let item: JellyfinItem
    private(set) var places: [Double] = []
    private let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")

    init() async throws {
        let video = try await TestVideo.shared.value
        try video.file.write(to: url)
        item = Theater.movie("movie", seconds: video.seconds)
    }

    func video(for item: JellyfinItem) -> LocalVideo? {
        LocalVideo(
            url: url, mediaSourceID: "source", subtitles: [], context: PlaybackContext(chapters: [], segments: [], trickplay: nil)
        )
    }

    func parts(of item: JellyfinItem) -> [JellyfinItem] { [] }
    func subtitles(for item: JellyfinItem, index: Int) async -> SubtitleCues? { nil }
    func nextEpisode(after item: JellyfinItem) -> JellyfinItem? { nil }
    func serverKnows(_ progress: OfflineProgress) {}

    func stopped(itemID: String, at seconds: Double) -> OfflineProgress? {
        places.append(seconds)
        return nil
    }
}

/// A library, a player, and someone who watches what the screen says.
@MainActor
private final class Theater {
    /// GitHub's computers have so few processors that several videos at once all stand still.
    private static let isSmallComputer = ProcessInfo.processInfo.activeProcessorCount < 8
    /// Waits pass faster than for people, but never so fast that a healthy video counts as stuck.
    static let second = Duration.milliseconds(isSmallComputer ? 250 : 100)
    /// The system's player can take a long time to start for the first time, which would look like trouble.
    private static let warmUp = Task { @MainActor in
        for _ in 0..<5 {
            guard let theater = try? await Theater(.init("first video", .file) { _ in .none }, isWarmUp: true) else { return }
            defer { theater.close() }
            if await eventually({ theater.controller.hasPlayed }) { return }
        }
    }

    let controller: PlaybackController
    let media: VideoServer
    let preferences: PlaybackPreferencesStore
    let audioEvents = NotificationCenter()
    private(set) var sawUnexplainedPause = false
    private let converter: VideoServer
    private let library: StubServer
    private let screen = AVPlayerLayer()
    private var watcher: Task<Void, Never>?
    private var hasEnded = false

    var conversions: Int { converter.requestedPaths.count }
    var requestedPreviews: Int { library.requestedPaths.count { $0.hasSuffix(".jpg") } }

    /// - Parameters:
    ///   - canConvert: Whether converting the video avoids the trouble.
    ///   - givesUp: Whether the app stops waiting as soon as it does for people. Seconds are so short here that
    ///     GitHub's computers sometimes stand still for that long, which says nothing about the app.
    init(
        _ situation: PlaybackTroubleTests.Situation,
        canConvert: Bool = true,
        givesUp: Bool = false,
        answersOtherQuestions: Bool = true,
        isOffline: Bool = false,
        speed: Float = 2,
        resumesAt: Int = 0,
        hasPreviews: Bool = false,
        isWarmUp: Bool = false,
        hasNextInPlaylist: Bool = false
    ) async throws {
        if !isWarmUp {
            await Self.warmUp.value
        }
        let video = try await TestVideo.shared.value
        let media = try await VideoServer(video: video, trouble: situation.trouble)
        let converter = try await VideoServer(video: video)
        self.media = media
        self.converter = converter
        let original = media.address(situation.source == .file ? VideoServer.filePath : VideoServer.playlistPath)
        let sent = media.address(VideoServer.playlistPath)
        let conversion = canConvert ? converter.address(VideoServer.playlistPath) : original
        let sheet = TestPicture.png(width: 20, height: 10)
        let library = StubServer { request in
            guard request.url?.path.hasSuffix("PlaybackInfo") == true else {
                if let part = request.url.flatMap({ media.answer(at: $0.path) }) {
                    return .init(data: part)
                }
                if !answersOtherQuestions, request.url?.path == "/Users/Me" {
                    return .init(failure: URLError(.cannotConnectToHost))
                }
                if hasPreviews, request.url?.path.hasSuffix(".jpg") == true {
                    return .init(data: sheet)
                }
                if hasPreviews, request.url?.query()?.contains("Trickplay") == true {
                    // Two moments in each of four sheets.
                    return .init(json: """
                    {"Trickplay":{"source":{"320":{"Width":10,"Height":10,"TileWidth":2,"TileHeight":1,\
                    "ThumbnailCount":8,"Interval":1000}}}}
                    """)
                }
                return .init(json: StubServer.items([]))
            }
            let mustConvert = request.jsonBody?["AllowVideoStreamCopy"] as? Bool == false
            let isConverted = mustConvert || situation.source == .converted
            let address = mustConvert ? conversion : situation.source == .file ? original : sent
            return .init(json: """
            {"PlaySessionId":"play","MediaSources":[{
              "Id":"source","Container":"mkv","SupportsTranscoding":true,"MediaStreams":[],
              "RunTimeTicks":\(video.seconds)0000000,
              "TranscodingUrl":"\(address)?SegmentContainer=mp4&TranscodeReasons=\(isConverted ? "VideoCodecNotSupported" : "ContainerNotSupported")"
            }]}
            """)
        }
        self.library = library
        let defaults = MemoryDefaults()
        preferences = PlaybackPreferencesStore(defaults: defaults)
        let movie = Self.movie("movie", seconds: video.seconds, stoppedAt: resumesAt)
        // Nothing here depends on how fast the video goes, and everything waits for it.
        preferences.update { $0.playbackSpeed = speed }
        controller = PlaybackController(
            client: library.client(for: StubServer.session(user: "ana")),
            item: movie,
            queue: hasNextInPlaylist ? [movie, Self.movie("next", seconds: video.seconds)] : [],
            preferencesStore: preferences,
            copyStore: VideoCopyStore(defaults: defaults),
            second: Self.second,
            patience: givesUp ? 45 : 200,
            isOffline: { isOffline },
            deviceLanguages: [],
            audioEvents: audioEvents,
            handleFailure: { UserFacingError.message(for: $0) }
        )
        showPicture()
        watch()
        await controller.prepare()
    }

    static func movie(_ id: String, seconds: Int, stoppedAt: Int = 0) -> JellyfinItem {
        JellyfinItem(
            id: id, name: "Movie", type: "Movie", overview: nil, productionYear: nil, seriesID: nil,
            runTimeTicks: Int64(seconds) * 10_000_000, imageTags: nil, backdropImageTags: nil,
            userData: UserData(playbackPositionTicks: Int64(stoppedAt) * 10_000_000, played: false)
        )
    }

    /// The system only plays a video in parts when there's somewhere to show it.
    private func showPicture() {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        screen.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
        window?.layer.addSublayer(screen)
    }

    private func watch() {
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.screen.player !== self.controller.player {
                    self.screen.player = self.controller.player
                }
                self.look()
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private var pausedLooks = 0

    private func look() {
        let length = Double(controller.item.runTimeTicks ?? 0) / 10_000_000
        if controller.currentPlaybackSeconds >= length - 1 {
            hasEnded = hasEnded || !controller.isPlaying
        }
        // Going from one state to the next takes the system a moment.
        let isUnexplained = controller.player != nil && !controller.isPlaying && !controller.isBuffering
            && !controller.isReconnecting && controller.errorMessage == nil && !hasEnded
        pausedLooks = isUnexplained ? pausedLooks + 1 : 0
        if pausedLooks >= 25 {
            sawUnexplainedPause = true
        }
    }

    /// What to look at when a test fails on another computer.
    var situationNow: Comment {
        let player = controller.player
        let length = player?.currentItem?.duration.seconds ?? 0
        return """
        At \(controller.currentPlaybackSeconds) of \(length) seconds, playing: \(controller.isPlaying), \
        buffering: \(controller.isBuffering), waiting: \(controller.waiting.wait.map(String.init(describing:)) ?? "no"), \
        opening again: \(controller.isReconnecting), \
        problem: \(controller.errorMessage ?? "none"), player: \(player?.timeControlStatus.rawValue ?? -1) at \
        \(player?.currentTime().seconds ?? -1), video: \(player?.currentItem?.status.rawValue ?? -1), \
        previews: \(controller.playbackContext.trickplay != nil), last requests: \(media.requestedPaths.suffix(8))
        """
    }

    func eventuallyWithinAMinute(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<2 where await eventually(condition) { return true }
        return false
    }

    func playsToTheEnd() async -> Bool {
        await eventuallyWithinAMinute { hasEnded }
    }

    func announceCall(_ type: AVAudioSession.InterruptionType) {
        audioEvents.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: type.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue
        ])
    }

    func close() {
        watcher?.cancel()
        controller.stop()
        screen.removeFromSuperlayer()
        media.stop()
        converter.stop()
    }
}

/// Simulators have no TV to send a video to.
private final class TVPlayer: AVPlayer, @unchecked Sendable {
    nonisolated(unsafe) var isOnTV = false
    override var isExternalPlaybackActive: Bool { isOnTV }
}
#endif
