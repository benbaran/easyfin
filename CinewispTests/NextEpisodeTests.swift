@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// The next episode opens during the last minute, which these short episodes are in from the beginning.
@MainActor
@Suite(.serialized, .fewVideosAtOnce, .timeLimit(.minutes(2)))
struct NextEpisodeTests {
    @Test
    func theNextEpisodeOpensByItselfAndThenGoesOn() async throws {
        let theater = try await MovieTheater(.originalPicture, isShow: true)
        let controller = theater.controller
        #expect(await eventually { controller.nextOpening != nil })
        let video = try #require(await controller.nextOpening?.video.value)
        #expect(video.plan.itemID == "next")
        #expect(video.player.rate == 0)
        #expect(controller.item.id == "movie")

        await controller.playNextEpisode()
        #expect(controller.item.id == "next")
        #expect(controller.player === video.player)
        #expect(controller.playbackPlan?.itemID == "next")
        #expect(controller.nextOpening == nil)
        #expect(await eventually { controller.currentPlaybackSeconds > 0.5 })
        // One question to the library was enough.
        #expect(theater.openings(of: "next") == 1)
        controller.stop()
    }

    @Test
    func nothingOpensEarlyWithoutAutoplay() async throws {
        let theater = try await MovieTheater(.originalPicture, isShow: true) { $0.autoplaysNextEpisode = false }
        let controller = theater.controller
        #expect(await eventually { controller.currentPlaybackSeconds > 2 })
        #expect(controller.shouldPromptForNextEpisode)
        #expect(controller.nextOpening == nil)
        #expect(theater.openings(of: "next") == 0)
        controller.stop()
    }

    @Test
    func anotherChoiceMeanwhileOpensItAgain() async throws {
        let theater = try await MovieTheater(.stream, isShow: true)
        let controller = theater.controller
        let video = try await openNext(in: controller)
        await controller.chooseSubtitles(try #require(controller.playbackPlan?.subtitleTracks[1]))
        await controller.playNextEpisode()
        #expect(controller.item.id == "next")
        #expect(controller.player !== video.player)
        #expect(controller.selectedSubtitleIndex == 4)
        #expect(await eventually { theater.discarded == 1 && video.player.currentItem == nil })
        controller.stop()
    }

    @Test
    func closingTheVideoThrowsTheNextOneAway() async throws {
        let theater = try await MovieTheater(.stream, isShow: true)
        let controller = theater.controller
        let video = try await openNext(in: controller)
        controller.stop()
        #expect(controller.nextOpening == nil)
        #expect(await eventually { theater.discarded == 1 && video.player.currentItem == nil })
        // Nobody watched it, so its place must stay as it was.
        #expect(await eventually { theater.stops == 1 })
        #expect(await stays(for: .milliseconds(100)) { theater.stops == 1 })
    }

    /// The credits and the countdown can take longer than the library keeps a stream that nobody watches.
    @Test
    func theNextEpisodeStaysReadyDuringTheCredits() async throws {
        let theater = try await MovieTheater(.stream, isShow: true, minute: .milliseconds(100))
        let controller = theater.controller
        _ = try await openNext(in: controller)
        #expect(await eventually { theater.keptReady >= 2 })
        // But not for good.
        #expect(await eventually { controller.nextOpening == nil && theater.discarded == 1 })
        controller.stop()
    }

    @Test
    func theNextEpisodeStartsInTheChosenLanguageToo() async throws {
        let theater = try await MovieTheater(.original, isShow: true, languages: PlaybackLanguages(audio: "fra", subtitles: .off))
        let controller = theater.controller
        let video = try await openNext(in: controller)
        await controller.playNextEpisode()
        #expect(controller.player === video.player)
        #expect(controller.selectedAudioIndex == 2)
        #expect(try await theater.hears(1))
        controller.stop()
    }

    private func openNext(in controller: PlaybackController) async throws -> OpenedVideo {
        #expect(await eventually { controller.nextEpisode != nil })
        controller.forgetNextEpisode()
        controller.openAhead(try #require(controller.nextEpisode))
        return try #require(await controller.nextOpening?.video.value)
    }
}
