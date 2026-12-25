import XCTest

final class PlaybackUITests: UITestCase {
    @MainActor
    func testRecentlyAddedMovieStillPlaysImmediately() {
        let app = launchApp(signedIn: true)

        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(show.appears(within: 10))
        show.swipeLeft()
        let movie = app.buttons["recently-added-demo-movie"]
        XCTAssertTrue(movie.appears(within: 5))
        movie.tap()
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

    @MainActor
    func testMusicBrowsingAndQueue() {
        verifyMusicBrowsingAndQueue(largestText: false)
    }

    @MainActor
    func testMusicControlsFitAtLargestTextSize() {
        verifyMusicBrowsingAndQueue(largestText: true)
    }

    @MainActor
    private func verifyMusicBrowsingAndQueue(largestText: Bool) {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: largestText ? [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ] : [])
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.appears(within: 10))
        browse.tap()
        app.buttons["browse-music"].tap()
        app.buttons["music-artists"].tap()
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
        XCTAssertTrue(app.buttons["music-queue-1"].exists)
        let toggle = app.buttons["music-play-pause"]
        for _ in 0..<5 {
            if toggle.isHittable { break }
            app.swipeUp()
        }
        assertControlsFit([
            app.buttons["music-previous"], toggle, app.buttons["music-next"]
        ], in: app)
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
        for _ in 0..<5 {
            if nextInQueue.frame.maxY < app.frame.maxY - 50 { break }
            app.swipeUp()
        }
        nextInQueue.tap()
        XCTAssertEqual(playing.label, "Open Sky")
        for _ in 0..<5 {
            if app.buttons["Close player"].isHittable { break }
            app.swipeDown()
        }
        app.buttons["Close player"].tap()
        XCTAssertTrue(song.appears(within: 5))

        app.tabBars.buttons["Home"].tap()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
        XCTAssertFalse(app.staticTexts["This video couldn't start"].exists)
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
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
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
    func testTimelineProvidesAccessibleSeekControl() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)

        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        resume.tap()
        let chapters = app.buttons["chaptersButton"]
        XCTAssertTrue(chapters.appears(within: 10))
        assertPlayerControlsFit(in: app)
        chapters.tap()

        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.appears(within: 5))
        XCTAssertEqual(slider.label, "Playback position")
        let initialValue = slider.value as? String
        slider.adjust(toNormalizedSliderPosition: 0.5)
        XCTAssertNotEqual(slider.value as? String, initialValue)
        XCTAssertFalse(app.buttons["Close player"].exists)
        XCTAssertFalse(app.buttons["chaptersButton"].exists)
        XCTAssertFalse(app.buttons["trackMenuButton"].exists)
        app.buttons["timelineDoneButton"].tap()
        XCTAssertTrue(app.buttons["Close player"].appears(within: 5))
        XCTAssertTrue(chapters.exists)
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

        app.buttons["chaptersButton"].tap()
        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.appears(within: 5))
        slider.adjust(toNormalizedSliderPosition: 1)
        app.buttons["Play from Here"].tap()

        let next = app.buttons["nextEpisodeButton"]
        XCTAssertTrue(next.appears(within: 5))
        XCTAssertFalse(app.buttons["skipSegmentButton"].exists)
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(app.staticTexts["The Great Story · S2 E5"].appears(within: 5))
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
        XCTAssertTrue(app.staticTexts["The Great Story · S2 E5"].appears(within: 20))
    }

    @MainActor
    func testNextEpisodeWaitsWhenAutoplayIsOff() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        setAutoplay(false, in: app)
        app.tabBars.buttons["Home"].tap()
        let episode = app.buttons["next-up-demo-episode"]
        XCTAssertTrue(episode.appears(within: 10))
        episode.tap()
        finishVideo(in: app)
        XCTAssertTrue(app.buttons["nextEpisodeButton"].appears(within: 5))
        XCTAssertFalse(app.buttons["cancelAutoplayButton"].exists)
        app.buttons["Close player"].tap()
        XCTAssertTrue(episode.appears(within: 5))
        setAutoplay(true, in: app)
    }

    @MainActor
    private func setAutoplay(_ isOn: Bool, in app: XCUIApplication) {
        openProfile(in: app)
        let toggle = app.switches["autoplay-toggle"]
        XCTAssertTrue(toggle.appears(within: 5))
        if (toggle.value as? String == "1") != isOn {
            toggle.switches.firstMatch.tap()
        }
        XCTAssertEqual(toggle.value as? String, isOn ? "1" : "0")
        app.buttons["profileDoneButton"].tap()
    }

    @MainActor
    private func finishVideo(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["chaptersButton"].appears(within: 10))
        app.buttons["chaptersButton"].tap()
        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.appears(within: 5))
        slider.adjust(toNormalizedSliderPosition: 1)
        // Slow machines can let go before the end, so drag past the edge until the time shows the last second.
        let time = app.staticTexts["timeline-preview-time"]
        let endTimes = ["0:44:59", "0:45:00"]
        for _ in 0..<3 where !endTimes.contains(time.label) {
            slider.coordinate(withNormalizedOffset: CGVector(dx: slider.normalizedSliderPosition, dy: 0.5))
                .press(forDuration: 0.2, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 1.2, dy: 0.5)))
        }
        XCTAssertTrue(endTimes.contains(time.label), "The slider stopped at \(time.label)")
        app.buttons["Play from Here"].tap()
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
        app.staticTexts["The turning point"].tap()

        XCTAssertTrue(app.staticTexts["This video couldn't start"].appears(within: 5))
        app.buttons["Try Again"].tap()
        XCTAssertTrue(chapters.appears(within: 5))
        chapters.tap()
        XCTAssertEqual(app.staticTexts["timeline-preview-time"].label, "0:14:00")
    }

    @MainActor
    private func assertPlayerControlsFit(in app: XCUIApplication) {
        assertControlsFit([
            app.buttons["Close player"],
            app.otherElements["airPlayButton"],
            app.buttons["chaptersButton"],
            app.buttons["trackMenuButton"]
        ], in: app)
    }

    @MainActor
    private func assertControlsFit(_ controls: [XCUIElement], in app: XCUIApplication) {
        for (index, control) in controls.enumerated() {
            XCTAssertTrue(control.exists)
            XCTAssertGreaterThanOrEqual(control.frame.width, 43.99)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            XCTAssertTrue(app.frame.contains(control.frame), "\(control.identifier) is outside the screen")
            if control.isEnabled {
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
