@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// A movie that the library keeps in two files.
@MainActor
@Suite(.serialized, .fewVideosAtOnce, .timeLimit(.minutes(2)))
struct SplitTitleTests {
    @Test
    func theSecondPartFollowsByItselfAndEndsTheMovie() async throws {
        let theater = try await MovieTheater(.originalPicture, isSplit: true)
        let controller = theater.controller
        #expect(controller.item.name == "One · Part 1")
        #expect(controller.parts.count == 2)
        // It counts as one video, so the timer waits for the last part.
        controller.setSleepTimer(.endOfItem)
        controller.seek(to: 6.5)
        #expect(await eventually { controller.item.id == "next" && controller.currentPlaybackSeconds > 0 })
        #expect(controller.item.name == "One · Part 2")
        #expect(controller.sleepTimer == .endOfItem)
        #expect(theater.openings(of: "next") == 1)
        #expect(await eventually { theater.titleMarks == ["goes on"] })

        controller.seek(to: 6.5)
        #expect(await eventually { controller.sleepTimer == .off })
        controller.stop()
        #expect(await eventually { theater.titleMarks == ["goes on", "watched"] })
    }

    @Test
    func anotherPartCanBeChosen() async throws {
        let theater = try await MovieTheater(.originalPicture, isSplit: true)
        let controller = theater.controller
        await controller.playPart(controller.parts[1])
        #expect(controller.item.id == "next")
        #expect(controller.errorMessage == nil)
        await controller.playPart(controller.parts[0])
        #expect(controller.item.id == "movie")
        #expect(controller.parts.count == 2)
        controller.stop()
    }

    @Test
    func aWholeMovieHasNoParts() async throws {
        let theater = try await MovieTheater(.originalPicture)
        #expect(theater.controller.parts.isEmpty)
        #expect(theater.controller.item.name == "One")
        theater.controller.stop()
        #expect(theater.titleMarks.isEmpty)
    }
}
