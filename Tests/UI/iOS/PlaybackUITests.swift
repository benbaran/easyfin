import XCTest

final class PlaybackUITests: UITestCase {
    @MainActor
    func testRecentlyAddedMovieOpensItsPage() {
        let app = launchApp(signedIn: true)

        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        let movie = app.buttons["recently-added-demo-movie"]
        scrollTo(movie, in: app)
        movie.tap()
        // Every poster opens a page. Only the wide pictures with a play symbol start at once.
        let play = app.buttons["playButton"]
        XCTAssertTrue(play.appears(within: 5))
        XCTAssertFalse(app.staticTexts["Demo playback"].exists)
        play.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testPlaybackArtworkSurvivesBackgrounding() {
        let app = launchApp(signedIn: true)
        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))

        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
        app.buttons["Close player"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].appears(within: 5))
    }

    /// As from the widget, Siri, or the top of the Apple TV Home Screen, while something else is on.
    @MainActor
    func testATitleOpenedDuringAnotherOneStarts() throws {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))

        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "easyfin://play/demo-episode?profile=demo")))

        XCTAssertTrue(app.staticTexts["The Great Story, Season 2, Episode 4"].appears(within: 15))
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testMusicControlsFitAtLargestTextSize() {
        let app = openFirstSong(extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        let shuffle = app.buttons["music-shuffle"]
        for _ in 0..<5 where !shuffle.isHittable {
            app.swipeUp()
        }
        assertControlsFit([
            app.buttons["music-lyrics"], shuffle, app.buttons["music-repeat"], app.buttons["music-sleep"]
        ], in: app)
    }

    @MainActor
    func testMusicControlsStayInViewWithTheDeviceOnItsSide() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let browse = app.buttons["Browse"].firstMatch
        XCTAssertTrue(browse.appears(within: 10))
        browse.tap()
        app.buttons["browse-library-demo-music-library"].tap()
        app.buttons["music-artists"].tap()
        app.buttons["music-artist-demo-artist"].tap()
        app.buttons["music-album-demo-album"].tap()
        app.buttons["music-song-demo-song-1"].tap()
        let toggle = app.buttons["music-play-pause"]
        XCTAssertTrue(toggle.appears(within: 5))
        let upright = XCTAttachment(screenshot: app.screenshot())
        upright.name = "music-upright"
        upright.lifetime = .keepAlways
        add(upright)
        turnOnItsSide(app)
        let next = app.buttons["music-queue-1"]
        XCTAssertTrue(next.appears(within: 5))
        waitUntilStill(toggle)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "music-landscape"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // Everything someone needs shows without scrolling, with the queue beside the song.
        for control in [toggle, app.buttons["music-next"], app.buttons["music-shuffle"], next] {
            XCTAssertTrue(control.isHittable, control.identifier)
            XCTAssertTrue(app.frame.contains(control.frame), control.identifier)
        }
        XCTAssertGreaterThan(next.frame.minX, toggle.frame.maxX)
    }

    @MainActor
    private func openFirstSong(extraArguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: extraArguments)
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.appears(within: 10))
        browse.tap()
        app.buttons["browse-library-demo-music-library"].tap()
        XCTAssertTrue(app.buttons["music-home-demo-album"].appears(within: 5), "Music starts with its albums")
        let artists = app.buttons["music-artists"]
        scrollTo(artists, in: app)
        artists.tap()
        let artist = app.buttons["music-artist-demo-artist"]
        XCTAssertTrue(artist.appears(within: 5))
        artist.tap()
        app.buttons["music-album-demo-album"].tap()
        let song = app.buttons["music-song-demo-song-1"]
        XCTAssertTrue(song.appears(within: 5))
        song.tap()
        let playing = app.staticTexts["music-now-playing"]
        XCTAssertTrue(playing.appears(within: 5))
        XCTAssertEqual(playing.label, "First Light")
        let toggle = app.buttons["music-play-pause"]
        for _ in 0..<5 {
            if toggle.isHittable { break }
            app.swipeUp()
        }
        assertControlsFit([
            app.buttons["music-previous"], toggle, app.buttons["music-next"]
        ], in: app)
        return app
    }

    @MainActor
    func testMusicBrowsingAndQueue() {
        let app = openFirstSong()
        let playing = app.staticTexts["music-now-playing"]
        checkMusicOptions(in: app)
        XCTAssertFalse(app.buttons["music-previous"].isEnabled)
        app.buttons["music-play-pause"].tap()
        XCTAssertTrue(app.buttons["music-play-pause"].label.contains("Play"))
        app.buttons["music-play-pause"].tap()
        app.buttons["music-next"].tap()
        XCTAssertEqual(playing.label, "Open Sky")
        XCTAssertFalse(app.buttons["music-next"].isEnabled)
        app.buttons["music-previous"].tap()
        XCTAssertEqual(playing.label, "First Light")
        let nextInQueue = app.buttons["music-queue-1"]
        scrollTo(nextInQueue, in: app)
        nextInQueue.tap()
        XCTAssertEqual(playing.label, "Open Sky")
        for _ in 0..<5 {
            if app.buttons["Close player"].isHittable { break }
            app.swipeDown()
        }
        app.buttons["Close player"].tap()
        XCTAssertTrue(app.buttons["music-song-demo-song-1"].appears(within: 5))

        app.tabBars.buttons["Home"].tap()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        // The mini player can cover the middle of the card with large text.
        movie.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
        XCTAssertFalse(app.staticTexts["This video couldn't start"].exists)
    }

    /// Shuffle, repeat, and the sleep timer. Leaves the songs in order.
    @MainActor
    private func checkMusicOptions(in app: XCUIApplication) {
        let shuffle = app.buttons["music-shuffle"]
        for _ in 0..<5 where !shuffle.isHittable {
            app.swipeUp()
        }
        let lyrics = app.buttons["music-lyrics"]
        XCTAssertTrue(lyrics.appears(within: 5))
        assertControlsFit([lyrics, shuffle, app.buttons["music-repeat"], app.buttons["music-sleep"]], in: app)
        lyrics.tap()
        let line = app.buttons["lyric-1"]
        XCTAssertTrue(line.appears(within: 5))
        XCTAssertFalse(app.buttons["music-queue-1"].exists)
        line.tap()
        XCTAssertTrue(line.isSelected)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "music-lyrics"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        lyrics.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 5))
        for _ in 0..<5 where !shuffle.isHittable {
            app.swipeUp()
        }
        XCTAssertEqual(shuffle.value as? String, "Off")
        shuffle.tap()
        XCTAssertEqual(shuffle.value as? String, "On")
        XCTAssertEqual(app.staticTexts["music-now-playing"].label, "First Light")
        shuffle.tap()
        XCTAssertEqual(shuffle.value as? String, "Off")

        app.buttons["music-repeat"].tap()
        XCTAssertTrue(app.buttons["All Songs"].appears(within: 5))
        app.buttons["All Songs"].tap()
        XCTAssertEqual(app.buttons["music-repeat"].value as? String, "All Songs")
        app.buttons["music-repeat"].tap()
        XCTAssertTrue(app.buttons["Off"].appears(within: 5))
        app.buttons["Off"].tap()

        app.buttons["music-sleep"].tap()
        XCTAssertTrue(app.buttons["End of This Song"].appears(within: 5))
        app.buttons["30 Minutes"].tap()
        XCTAssertEqual(app.buttons["music-sleep"].value as? String, "30 Minutes")
        let previous = app.buttons["music-previous"]
        for _ in 0..<5 where !previous.isHittable {
            app.swipeDown()
        }
    }

    @MainActor
    func testPlayerControlsFitAtLargestTextSize() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        resume.tap()
        XCTAssertTrue(app.buttons["trackMenuButton"].appears(within: 10))
        assertPlayerControlsFit(in: app)

        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.width > app.frame.height },
            object: app
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 15), .completed)
        assertPlayerControlsFit(in: app)
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Playback Speed"].appears(within: 5))
        app.buttons["Playback Speed"].tap()
        let speed = app.buttons["1.5\u{00D7}"]
        for _ in 0..<3 {
            if speed.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(speed.isHittable)
        speed.tap()
        XCTAssertTrue(app.buttons["Close player"].appears(within: 5))
        app.buttons["Close player"].tap()
        XCTAssertTrue(resume.appears(within: 5))
    }

    @MainActor
    func testTimelineMovesToTheChosenMoment() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openSampleMovie(in: app)
        assertPlayerControlsFit(in: app)

        let timeline = app.sliders["Playback position"]
        XCTAssertTrue(timeline.exists)
        XCTAssertEqual(timeline.value as? String, "6 minutes of 18 minutes")
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "6:00")
        app.buttons["10 seconds forward"].tap()
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "6:10")
        app.buttons["10 seconds back"].tap()
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "6:00")
        scrub(to: 0, in: app)
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "0:00")

        app.buttons["chaptersButton"].tap()
        let chapter = app.buttons["chapter-2"]
        XCTAssertTrue(chapter.appears(within: 5))
        XCTAssertTrue(chapter.label.contains("The turning point"))
        chapter.tap()
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "14:00")
    }

    @MainActor
    func testControlsStepAsideWhilePlayingAndReturnWithATap() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openSampleMovie(in: app)
        let playPause = app.buttons["playPauseButton"]
        XCTAssertEqual(playPause.label, "Play")
        playPause.tap()
        XCTAssertTrue(playPause.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Close player"].exists)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(playPause.appears(within: 3))
        XCTAssertEqual(playPause.label, "Pause")

        // Hiding the controls must not close a menu that's still open.
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Playback Speed"].appears(within: 5))
        XCTAssertFalse(app.buttons["Playback Speed"].waitForNonExistence(timeout: 6))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(app.buttons["Playback Speed"].waitForNonExistence(timeout: 15))
        // A tap that lands just as the controls leave only brings them back, so on a slow machine it can take another.
        let paused = app.buttons.matching(NSPredicate(format: "identifier == 'playPauseButton' AND label == 'Play'")).firstMatch
        for _ in 0..<3 where !paused.exists {
            if !playPause.exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            }
            XCTAssertTrue(playPause.appears(within: 3))
            playPause.tap()
            _ = paused.waitForExistence(timeout: 2)
        }
        // Paused, the controls stay.
        XCTAssertFalse(playPause.waitForNonExistence(timeout: 6))
        XCTAssertEqual(playPause.label, "Play")
    }

    @MainActor
    func testTappingTwiceBesideThePictureSkips() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openSampleMovie(in: app)
        let elapsed = app.staticTexts["elapsedTime"]
        XCTAssertEqual(elapsed.label, "6:00")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).doubleTap()
        XCTAssertTrue(elapsed.waitForLabel("6:10"))
        // Skipping shows the timeline.
        XCTAssertTrue(app.buttons["playPauseButton"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)).doubleTap()
        XCTAssertTrue(elapsed.waitForLabel("6:00"))
    }

    /// While a TV shows the video, this screen is its remote: it stays, and only offers what works there.
    @MainActor
    func testPlayerBecomesARemoteForTheTV() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-on-tv"])
        openSampleMovie(in: app)
        XCTAssertTrue(app.staticTexts["Playing on Living Room TV"].exists)
        assertPlayerControlsFit(in: app)
        app.buttons["playPauseButton"].tap()
        XCTAssertFalse(app.buttons["playPauseButton"].waitForNonExistence(timeout: 6))
        app.buttons["subtitlesButton"].tap()
        XCTAssertTrue(app.buttons["subtitle-track-4"].appears(within: 5))
        XCTAssertFalse(app.buttons["Subtitle Size"].exists)
        app.buttons["subtitle-track-4"].tap()

        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.width > app.frame.height },
            object: app
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 15), .completed)
        // On iOS 18, XCTest can't tell whether the named Audio button can be tapped, so this taps it instead.
        assertPlayerControlsFit(in: app, checksTapping: false)
        XCTAssertFalse(app.buttons["fillScreenButton"].exists)
        XCTAssertFalse(app.buttons["smallWindowButton"].exists)
        app.buttons["audioButton"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Director's commentary"].appears(within: 5))
    }

    /// Closing the player leaves the video on the TV, so someone can look for what to watch next.
    @MainActor
    func testBrowsingWhileTheTVPlays() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-on-tv"])
        openSampleMovie(in: app)
        app.buttons["playPauseButton"].tap()
        app.buttons["Close player"].tap()

        let bar = app.buttons["mini-player"]
        XCTAssertTrue(bar.appears(within: 10))
        XCTAssertTrue(bar.label.contains("On Living Room TV"), bar.label)
        XCTAssertEqual(app.buttons["mini-player-play-pause"].label, "Pause")
        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(bar.appears(within: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)

        bar.tap()
        XCTAssertTrue(app.staticTexts["Playing on Living Room TV"].appears(within: 5))
        app.buttons["Close player"].tap()
        XCTAssertTrue(app.buttons["mini-player-stop"].appears(within: 5))
        app.buttons["mini-player-stop"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 15))

        // Anything else takes its place.
        app.tabBars.buttons["Home"].tap()
        openSampleMovie(in: app)
        XCTAssertTrue(app.staticTexts["Playing on Living Room TV"].exists)
    }

    @MainActor
    func testSubtitlesAndAudioAreOneTapAway() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openSampleMovie(in: app)
        app.buttons["playPauseButton"].tap()
        let spanish = app.buttons["subtitle-track-4"]
        openMenu("subtitlesButton", with: spanish, in: app)
        XCTAssertTrue(app.buttons["Subtitle Size"].exists)
        spanish.tap()
        // The controls can leave again before the button is read.
        let pause = app.buttons.matching(NSPredicate(format: "identifier == 'playPauseButton' AND label == 'Pause'")).firstMatch
        var goesOn = false
        for _ in 0..<3 where !goesOn {
            showControls(in: app)
            goesOn = pause.exists
        }
        XCTAssertTrue(goesOn, "The video goes on with other subtitles")
        openMenu("audioButton", with: app.buttons["Director's commentary"], in: app)
    }

    @MainActor
    func testLateOrMissingSubtitlesAreFixedInsideTheVideo() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openSampleMovie(in: app)
        app.buttons["subtitlesButton"].tap()
        XCTAssertTrue(app.buttons["Subtitle Timing"].appears(within: 5))
        app.buttons["Subtitle Timing"].tap()
        XCTAssertTrue(app.buttons["1 Second Earlier"].appears(within: 5))
        app.buttons["1 Second Earlier"].tap()

        app.buttons["subtitlesButton"].tap()
        XCTAssertTrue(app.buttons["Find Subtitles…"].appears(within: 5))
        app.buttons["Find Subtitles…"].tap()
        let match = app.buttons["subtitle-match-exact"]
        XCTAssertTrue(match.appears(within: 5))
        match.tap()
        XCTAssertTrue(match.waitForNonExistence(timeout: 15))

        app.buttons["subtitlesButton"].tap()
        XCTAssertTrue(app.buttons["subtitle-track-5"].appears(within: 5))
    }

    @MainActor
    private func openSampleMovie(in app: XCUIApplication) {
        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        resume.tap()
        XCTAssertTrue(app.buttons["chaptersButton"].appears(within: 10))
    }

    /// Drags along the timeline to a part of the video, from 0 at the start to 1 at the end.
    @MainActor
    private func scrub(to position: CGFloat, in app: XCUIApplication) {
        let timeline = app.sliders["Playback position"]
        XCTAssertTrue(timeline.appears(within: 5))
        // Letting go past an end still chooses that end, even on slow machines.
        let target = position <= 0 ? -0.1 : position >= 1 ? 1.1 : position
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: timeline.coordinate(withNormalizedOffset: CGVector(dx: target, dy: 0.5)))
    }

    @MainActor
    func testNextEpisodeAppearsNearTheEndWithoutASkipButton() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let episode = app.buttons["next-up-demo-episode"]
        XCTAssertTrue(episode.appears(within: 10))
        episode.tap()
        XCTAssertTrue(app.buttons["chaptersButton"].appears(within: 10))
        XCTAssertFalse(app.buttons["nextEpisodeButton"].exists)

        // Close to the end, but not finished, which would start the countdown.
        scrub(to: 0.9, in: app)
        let next = app.buttons["nextEpisodeButton"]
        let forward = app.buttons["10 seconds forward"]
        for _ in 0..<30 where !next.exists {
            forward.tap()
        }
        XCTAssertTrue(next.appears(within: 5))
        XCTAssertFalse(app.buttons["skipSegmentButton"].exists)
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(app.staticTexts["The Great Story, Season 2, Episode 5"].appears(within: 5))
        XCTAssertFalse(next.exists)
        app.buttons["Close player"].tap()
        XCTAssertTrue(episode.appears(within: 5))
    }

    @MainActor
    func testNextEpisodePlaysAfterACountdownUnlessCancelled() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let episode = app.buttons["next-up-demo-episode"]
        XCTAssertTrue(episode.appears(within: 10))
        episode.tap()
        finishVideo(in: app)
        let cancel = app.buttons["cancelAutoplayButton"]
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()
        XCTAssertFalse(app.staticTexts["autoplay-countdown"].exists)
        XCTAssertTrue(app.buttons["nextEpisodeButton"].exists)

        finishVideo(in: app)
        XCTAssertTrue(app.staticTexts["autoplay-countdown"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["The Great Story, Season 2, Episode 5"].appears(within: 25))
    }

    @MainActor
    func testAsksBeforePlayingMoreWhenNobodyIsAround() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-still-watching"])
        let episode = app.buttons["next-up-demo-episode"]
        XCTAssertTrue(episode.appears(within: 10))
        episode.tap()
        finishVideo(in: app)
        XCTAssertTrue(app.staticTexts["still-watching"].appears(within: 5))
        XCTAssertFalse(app.staticTexts["autoplay-countdown"].exists)
        XCTAssertTrue(app.buttons["Not Now"].exists)
        app.buttons["Keep Watching"].tap()
        XCTAssertTrue(app.staticTexts["The Great Story, Season 2, Episode 5"].appears(within: 5))
    }

    @MainActor
    func testSleepTimerIsRememberedWhileWatching() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        resume.tap()
        XCTAssertTrue(app.buttons["trackMenuButton"].appears(within: 10))
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Sleep Timer"].appears(within: 5))
        app.buttons["Sleep Timer"].tap()
        // A menu that opens slowly ignores the first tap.
        if !app.buttons["End of This Movie"].appears(within: 5) {
            app.buttons["Sleep Timer"].tap()
        }
        XCTAssertTrue(app.buttons["End of This Movie"].appears(within: 5))
        app.buttons["15 Minutes"].tap()
        app.buttons["trackMenuButton"].tap()
        app.buttons["Sleep Timer"].tap()
        let chosen = app.buttons["15 Minutes"]
        XCTAssertTrue(chosen.appears(within: 5))
        XCTAssertTrue(chosen.isSelected || chosen.images["checkmark"].exists)
    }

    /// The library keeps this episode in two files, which play like one.
    @MainActor
    func testATitleInTwoPartsPlaysEither() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        let episode = app.buttons["The Great Story, Season 2, Episode 5, The Road Ahead"]
        scrollTo(episode, in: app)
        episode.tap()
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '45'")).firstMatch.appears(within: 5))
        app.buttons["playButton"].tap()
        XCTAssertTrue(app.staticTexts["The Road Ahead · Part 1"].appears(within: 10))
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Part"].appears(within: 5))
        app.buttons["Part"].tap()
        // A menu that opens slowly ignores the first tap.
        if !app.buttons["Part 2"].appears(within: 5) {
            app.buttons["Part"].tap()
        }
        app.buttons["Part 2"].tap()
        XCTAssertTrue(app.staticTexts["The Road Ahead · Part 2"].appears(within: 5))
    }

    @MainActor
    private func finishVideo(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["chaptersButton"].appears(within: 10))
        scrub(to: 1, in: app)
    }

    @MainActor
    func testTryAgainKeepsThePlaceWherePlaybackFailed() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-playback-failure"])
        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        resume.tap()
        let chapters = app.buttons["chaptersButton"]
        XCTAssertTrue(chapters.appears(within: 10))
        chapters.tap()
        let chapter = app.buttons["chapter-2"]
        XCTAssertTrue(chapter.appears(within: 5))
        chapter.tap()

        XCTAssertTrue(app.staticTexts["This video couldn't start"].appears(within: 5))
        app.buttons["Try Again"].tap()
        XCTAssertTrue(chapters.appears(within: 5))
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "14:00")
    }

    @MainActor
    func testALongWaitSaysWhatIsHappening() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-slow-video"])
        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        resume.tap()
        let explanation = app.staticTexts["playback-wait"].firstMatch
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(explanation.appears(within: 10))
            XCTAssertTrue(explanation.label.contains("Converting this video…"), explanation.label)
            // The other controls only come once the video is open.
            XCTAssertTrue(app.buttons["10 seconds back"].appears(within: 10))
            waitUntilStill(app.buttons["Close player"])
            let controls = [
                app.buttons["Close player"],
                app.buttons["10 seconds back"],
                app.buttons["10 seconds forward"],
                app.buttons["lowerQualityButton"],
                app.buttons["trackMenuButton"]
            ]
            assertControlsFit(controls, in: app)
            // It would cover them when the text is very large.
            XCTAssertFalse(app.buttons["skipSegmentButton"].exists)
            for control in controls {
                XCTAssertFalse(explanation.frame.intersects(control.frame), "The explanation covers \(control)")
            }
        }
        XCUIDevice.shared.orientation = .portrait
        app.buttons["Close player"].tap()
        XCTAssertTrue(resume.appears(within: 10))
    }

    @MainActor
    private func assertPlayerControlsFit(in app: XCUIApplication, checksTapping: Bool = true) {
        assertControlsFit([
            app.buttons["Close player"],
            app.otherElements["airPlayButton"],
            app.buttons["10 seconds back"],
            app.buttons["playPauseButton"],
            app.buttons["10 seconds forward"],
            app.buttons["chaptersButton"],
            app.buttons["subtitlesButton"],
            app.buttons["audioButton"],
            app.buttons["trackMenuButton"]
        ], in: app, checksTapping: checksTapping)
    }

    @MainActor
    private func assertControlsFit(_ controls: [XCUIElement], in app: XCUIApplication, checksTapping: Bool = true) {
        for (index, control) in controls.enumerated() {
            XCTAssertTrue(control.exists)
            XCTAssertGreaterThanOrEqual(control.frame.width, 43.99)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            XCTAssertTrue(app.frame.contains(control.frame), "\(control.identifier) is outside the screen")
            if checksTapping, control.isEnabled {
                XCTAssertTrue(control.isHittable)
            }
            for other in controls.dropFirst(index + 1) {
                XCTAssertFalse(control.frame.intersects(other.frame), "Player controls overlap")
            }
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}

private extension XCUIElement {
    @MainActor
    func waitForLabel(_ label: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: self)
        return XCTWaiter.wait(for: [expectation], timeout: 15) == .completed
    }
}
