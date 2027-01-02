@preconcurrency import AVFoundation
@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Choices made while a video plays. The library starts over each time a video opens, so only what truly needs another
/// stream may open it again.
@MainActor
@Suite(.fewVideosAtOnce, .timeLimit(.minutes(2)))
struct TrackChoiceTests {
    // MARK: A stream holds every text subtitle

    @Test
    func subtitlesOfAStreamChangeWhileItPlays() async throws {
        let theater = try await MovieTheater(.stream)
        let controller = theater.controller
        let player = try #require(controller.player)
        let tracks = try #require(controller.playbackPlan).subtitleTracks
        #expect(await theater.shows(nil))
        #expect(!controller.canMoveSubtitles)

        // Two of them have the same language, so only their order tells them apart.
        for (position, index) in [(2, 5), (0, 3), (1, 4)] {
            await controller.chooseSubtitles(try #require(tracks.first { $0.index == index }))
            #expect(await theater.shows(position))
            #expect(controller.selectedSubtitleIndex == index)
            #expect(controller.playbackPlan?.selectedSubtitleIndex == index)
            #expect(controller.canMoveSubtitles)
        }
        await controller.chooseSubtitles(nil)
        #expect(await theater.shows(nil))
        #expect(controller.selectedSubtitleIndex == -1)
        #expect(controller.player === player)
        #expect(theater.openings == 1)
        #expect(theater.stops == 0)
        controller.stop()
    }

    @Test
    func subtitlesOfAStreamMoveWithoutOpeningItAgain() async throws {
        let theater = try await MovieTheater(.stream)
        let controller = theater.controller
        let track = try #require(controller.playbackPlan?.subtitleTracks.first)
        await controller.chooseSubtitles(track)
        await controller.updateSubtitleDelay(2)
        // The player can't move its own, so the app draws the same words instead.
        #expect(controller.drawnSubtitles.isRunning)
        #expect(await theater.shows(nil))
        await controller.updateSubtitleDelay(-1)
        #expect(controller.canMoveSubtitles)
        #expect(theater.wordRequests == 1)

        // The next ones start on time, shown by the player again.
        await controller.chooseSubtitles(track)
        #expect(!controller.drawnSubtitles.isRunning)
        #expect(controller.subtitleDelay == 0)
        #expect(await theater.shows(0))
        #expect(theater.openings == 1)
        controller.stop()
    }

    /// The library draws them into the picture.
    @Test
    func subtitlesMadeOfPicturesNeedAnotherStream() async throws {
        let theater = try await MovieTheater(.stream)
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
        let theater = try await MovieTheater(.original)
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
        let theater = try await MovieTheater(.original, hasWords: false)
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
        let theater = try await MovieTheater(.original, hasWords: false, wordsAfter: gate)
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
        let theater = try await MovieTheater(.original)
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
    func theLanguageFollowsTheVideoToATV() async throws {
        let theater = try await MovieTheater(.original)
        let controller = theater.controller
        let french = try #require(controller.playbackPlan?.audioTracks.last)
        await controller.chooseAudio(french)
        await controller.movedToAnotherScreen(true)
        #expect(controller.playbackPlan?.isOriginal == false)
        #expect(controller.selectedAudioIndex == french.index)
        controller.stop()
    }

    @Test
    func theLanguageOfAnOriginalChangesWhileItPlays() async throws {
        let theater = try await MovieTheater(.original)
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

    // MARK: An original starts with every choice

    @Test
    func anOriginalStartsInAnotherLanguage() async throws {
        let theater = try await MovieTheater(.original, languages: PlaybackLanguages(audio: "fra", subtitles: .off))
        let plan = try #require(theater.controller.playbackPlan)
        #expect(plan.isOriginal)
        #expect(plan.needsSoundChoice)
        #expect(theater.controller.selectedAudioIndex == 2)
        #expect(try await theater.hears(1))
        #expect(theater.stops == 0)
        theater.controller.stop()
    }

    /// The file has fewer languages than the library lists, so it's unclear which is which.
    @Test
    func aLanguageThePlayerCannotFindComesFromAStream() async throws {
        let theater = try await MovieTheater(.originalWithoutSound, languages: PlaybackLanguages(audio: "fra", subtitles: .off))
        #expect(await eventually { theater.controller.playbackPlan?.isOriginal == false })
        #expect(theater.controller.selectedAudioIndex == 2)
        #expect(theater.controller.errorMessage == nil)
        theater.controller.stop()
    }

    /// Apple's player shows the picture, and doesn't say that it leaves out the sound.
    @Test
    func anOriginalWhoseSoundThePlayerCannotFindGetsNewSound() async throws {
        let theater = try await MovieTheater(.originalWithoutSound)
        let controller = theater.controller
        #expect(await eventually { controller.playbackPlan?.isOriginal == false })
        #expect(theater.openings == 2)
        // The picture stays as it is.
        #expect(theater.kept == [[true, true], [true, false]])
        #expect(controller.errorMessage == nil)
        controller.stop()
    }

    @Test
    func anOriginalThatHasNoSoundPlaysAsItIs() async throws {
        let theater = try await MovieTheater(.originalPicture)
        #expect(await eventually { theater.controller.hasPlayed })
        #expect(await stays(for: .milliseconds(300)) { theater.openings == 1 })
        theater.controller.stop()
    }

    @Test(arguments: [true, false])
    func anOriginalStartsWithSubtitles(hasWords: Bool) async throws {
        let languages = PlaybackLanguages(subtitles: .language("spa"))
        let theater = try await MovieTheater(.originalPicture, languages: languages, hasWords: hasWords)
        let controller = theater.controller
        // Without words, a stream has to bring them.
        #expect(await eventually { hasWords ? controller.drawnSubtitles.isRunning : controller.playbackPlan?.isOriginal == false })
        #expect(controller.playbackPlan?.isOriginal == hasWords)
        #expect(controller.selectedSubtitleIndex == 4)
        #expect(theater.wordRequests == 1)
        controller.stop()
    }

    // MARK: The small window

    @Test
    func wordsBecomePartOfThePicture() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        try await TestVideo.shared.value.file.write(to: file)
        let asset = AVURLAsset(url: file)
        let photographer = AVAssetImageGenerator(asset: asset)
        photographer.requestedTimeToleranceBefore = .zero
        photographer.requestedTimeToleranceAfter = .zero
        #expect(try await !Self.hasWords(photographer.image(at: CMTime(value: 2, timescale: 1)).image))

        let cues = SubtitleCues("WEBVTT\n\n00:01.000 --> 00:03.000\nHello")
        photographer.videoComposition = await WordsInPicture.composition(for: asset, cues: cues, delay: 1, percentOfPicture: 4.5)
        #expect(photographer.videoComposition != nil)
        // They come a second later than the file says.
        #expect(try await !Self.hasWords(photographer.image(at: CMTime(value: 3, timescale: 2)).image))
        #expect(try await Self.hasWords(photographer.image(at: CMTime(value: 3, timescale: 1)).image))
    }

    @Test
    func theVideoGoesOnWhenTheSmallWindowOpensAndCloses() async throws {
        let theater = try await MovieTheater(.originalPicture)
        let controller = theater.controller
        let player = try #require(controller.player), item = try #require(player.currentItem)
        await controller.chooseSubtitles(try #require(controller.playbackPlan?.subtitleTracks.first))
        #expect(controller.drawnSubtitles.isRunning)
        #expect(item.videoComposition == nil)
        #expect(await eventually { item.currentTime().seconds > 1 })

        for isFloating in [true, false] {
            let place = item.currentTime().seconds
            controller.isFloating = isFloating
            #expect(await eventually { (item.videoComposition != nil) == isFloating && controller.pendingSeeks == 0 })
            #expect((controller.subtitleText == nil) || !isFloating)
            // The first time, the player says for a moment that it's paused.
            #expect(await eventually { item.currentTime().seconds > place + 0.5 && player.rate > 0 })
        }
        // Someone who changes their mind right away doesn't stop the video either.
        for isFloating in [true, false, true, false] {
            controller.isFloating = isFloating
            await Task.yield()
        }
        await controller.showWordsInSmallWindow()
        #expect(item.videoComposition == nil)
        #expect(player.rate > 0)
        #expect(controller.player === player)
        #expect(theater.openings == 1)
        controller.stop()
    }

    @Test(arguments: [true, false])
    func onlyTheViewerPausesTheVideo(isPausedByViewer: Bool) async throws {
        let theater = try await MovieTheater(.originalPicture)
        let controller = theater.controller
        let player = try #require(controller.player)
        await controller.chooseSubtitles(try #require(controller.playbackPlan?.subtitleTracks.first))
        #expect(await eventually { controller.isPlaying && player.timeControlStatus == .playing })
        controller.isFloating = true
        await controller.showWordsInSmallWindow()
        if isPausedByViewer {
            let place = player.currentTime().seconds
            #expect(await eventually { player.currentTime().seconds > place + 1.2 && player.timeControlStatus == .playing })
        }
        // With the button of the window, or by itself, as the player sometimes does just after the window opens.
        player.pause()
        controller.isFloating = false
        await controller.showWordsInSmallWindow()
        #expect(player.currentItem?.videoComposition == nil)
        #expect(isPausedByViewer ? await stays(for: .milliseconds(500)) { player.rate == 0 } : player.rate > 0)
        controller.stop()
    }

    @Test
    func movedWordsOfAStreamStayInTheSmallWindow() async throws {
        let theater = try await MovieTheater(.stream)
        let controller = theater.controller
        await controller.chooseSubtitles(try #require(controller.playbackPlan?.subtitleTracks[1]))
        await controller.updateSubtitleDelay(2)
        #expect(await theater.shows(nil))
        controller.isFloating = true
        await controller.showWordsInSmallWindow()
        #expect(await theater.shows(1))
        controller.isFloating = false
        await controller.showWordsInSmallWindow()
        #expect(await theater.shows(nil))
        #expect(controller.drawnSubtitles.isRunning)
        controller.stop()
    }

    /// Each picture of the test video has a single shade, so anything else in it was added.
    private static func hasWords(_ picture: CGImage) throws -> Bool {
        var shades = [UInt8](repeating: 0, count: picture.width * picture.height)
        try shades.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(
                data: bytes.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        }
        return Int(shades.max() ?? 0) - Int(shades.min() ?? 0) > 60
    }

    // MARK: Quality

    @Test
    func onlyAnotherPictureOpensTheVideoAgain() async throws {
        let theater = try await MovieTheater(.stream)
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
        let theater = try await MovieTheater(.original)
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
        let theater = try await MovieTheater(.silentStream)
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
        let theater = try await MovieTheater(.silentStream, minute: .milliseconds(200))
        let controller = theater.controller
        #expect(theater.pauseReports == 0)
        controller.togglePlayback()
        #expect(await eventually { theater.pauseReports >= 2 })
        controller.togglePlayback()
        #expect(await eventually { !controller.reports.keepsPausedVideoReady })
        controller.togglePlayback()
        controller.stop()
        #expect(!controller.reports.keepsPausedVideoReady)
    }
}
