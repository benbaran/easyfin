import AVFoundation
@testable import Cinewisp
import Foundation
import Testing
import UIKit

@MainActor
struct PlaybackControllerTests {
    private let defaults = UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)") ?? .standard

    @Test
    func startsPlaybackAndTellsTheServer() async {
        let server = mediaServer()
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(controller.player != nil)
        #expect(controller.errorMessage == nil)
        #expect(controller.playbackPlan?.mediaSourceID == "source")
        #expect(server.requestedPaths.contains("/Sessions/Playing"))

        controller.stop()
        #expect(controller.player == nil)
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing/Stopped") })
    }

    @Test
    func closingWhileTheServerIsAnsweringNeverStartsTheSound() async throws {
        let server = mediaServer(startDelay: 0.5)
        let controller = makeController(server: server, queue: [Self.episode(1)])
        let preparation = Task { await controller.prepare() }
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing") })
        let player = try #require(controller.player)
        controller.stop()
        await preparation.value
        #expect(player.rate == 0)
        #expect(controller.player == nil)
    }

    @Test
    func aProblemIsExplainedAndTryAgainRecovers() async {
        let attempts = Attempts()
        let working = mediaServer()
        let server = StubServer { request in
            request.url?.path.hasSuffix("PlaybackInfo") == true && attempts.next() == 1
                ? .init(status: 500)
                : working.reply(request)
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
    func waitsForTheViewerWhenAutoplayIsOff() async {
        PlaybackPreferencesStore(defaults: defaults).update { $0.autoplaysNextEpisode = false }
        let controller = makeController(server: mediaServer(), queue: [Self.episode(1)])
        await controller.prepare()
        #expect(await eventually { controller.nextEpisode != nil })
        endCurrentItem(of: controller)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(controller.autoplayEpisode == nil)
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
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10), format: .init(for: .init(displayScale: 1)))
            .pngData { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
                UIColor.blue.setFill()
                context.fill(CGRect(x: 10, y: 0, width: 10, height: 10))
            }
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
            return media.reply(request)
        }
        let controller = makeController(server: server, queue: [Self.episode(1)])
        await controller.prepare()
        #expect(await eventually { controller.playbackContext.trickplay != nil })
        await controller.loadPreview(at: 0)
        let first = try #require(controller.previewImage?.pngData())
        await controller.loadPreview(at: 15)
        let second = try #require(controller.previewImage?.pngData())
        #expect(first != second)
        #expect(server.requestedPaths.filter { $0.hasSuffix("0.jpg") }.count == 1)
        controller.stop()
    }

    private func makeController(server: StubServer, queue: [JellyfinItem]) -> PlaybackController {
        PlaybackController(
            client: server.client(for: StubServer.session(user: "ana")),
            item: queue[0],
            queue: queue,
            preferencesStore: PlaybackPreferencesStore(defaults: defaults),
            presentableMessage: { UserFacingError.message(for: $0) }
        )
    }

    private func endCurrentItem(of controller: PlaybackController) {
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: controller.player?.currentItem)
    }

    private func mediaServer(startDelay: TimeInterval = 0) -> StubServer {
        StubServer { request in
            let path = request.url?.path ?? ""
            if path == "/Sessions/Playing" {
                Thread.sleep(forTimeInterval: startDelay)
            }
            if path.hasSuffix("PlaybackInfo") {
                return .init(json: """
                {"PlaySessionId":"play","MediaSources":[{
                  "Id":"source","Container":"mp4","SupportsDirectPlay":true,
                  "MediaStreams":[
                    {"Type":"Audio","Index":1,"Language":"eng","IsDefault":true},
                    {"Type":"Subtitle","Index":2,"Language":"spa"}
                  ]
                }]}
                """)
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
