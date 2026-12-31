import XCTest

/// Watching and listening.
final class PlaybackUITests: TVTestCase {
    @MainActor
    func testHomePlaybackAndMenu() {
        let app = launchSignedInApp()

        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: resume
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 15), .completed)
        XCUIRemote.shared.press(.select)

        // The system's player names its controls differently in each version, so look for what people read.
        func control(_ name: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        }
        XCTAssertTrue(opensPlaybackBar(in: app))
        XCTAssertTrue(control("The Great Adventure").exists)
        for name in ["Subtitles", "Audio", "Playback Speed", "Video Quality", "Sleep Timer"] {
            XCTAssertTrue(control(name).exists, "\(name) should be in the playback bar")
        }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(control("Off").appears(within: 5))
        XCTAssertTrue(control("Largest").exists)
        // Each press closes one thing. Home gets its highlight back when nothing is left on top of it.
        for _ in 0..<5 where !resume.wait(for: \.hasFocus, toEqual: true, timeout: 2) {
            XCUIRemote.shared.press(.menu)
        }
        XCTAssertTrue(resume.appears(within: 10))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: resume
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 15), .completed)
    }

    @MainActor
    func testPlayButtonStartsTheHighlightedTitle() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(opensPlaybackBar(in: app))
    }

    @MainActor
    func testPlayButtonStartsTheTitleOnItsPage() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["heroDetailsButton"])
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["addToPlaylistButton"].appears(within: 10))
        // The page ignores presses until it has finished sliding in.
        assertFocused(app.buttons["playButton"])
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(opensPlaybackBar(in: app))
    }

    /// Opens the playback bar, which is only there while a video is.
    @MainActor
    private func opensPlaybackBar(in app: XCUIApplication) -> Bool {
        // Skip Recap holds focus until it's used, and the system doesn't describe it to tests. The player ignores
        // presses until it has taken focus, and some versions list the playback bar's buttons while it's hidden,
        // so highlighting Subtitles, its first button, is what shows that it's open.
        let subtitles = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Subtitles' AND hasFocus == true")).firstMatch
        for _ in 0..<5 {
            XCUIRemote.shared.press(.select)
            for _ in 0..<2 {
                XCUIRemote.shared.press(.up)
                if subtitles.appears(within: 2) { return true }
            }
        }
        return false
    }

    @MainActor
    func testMusicBrowsingAndQueueWithRemote() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        XCUIRemote.shared.press(.down)
        assertFocused(library)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        let music = app.buttons["browse-library-demo-music-library"]
        assertFocused(music)
        XCUIRemote.shared.press(.select)
        let artists = app.buttons["music-artists"]
        XCTAssertTrue(artists.appears(within: 5))
        assertFocused(app.buttons["music-albums"])
        moveDownUntilFocused(artists)
        XCUIRemote.shared.press(.select)
        let artist = app.buttons["music-artist-demo-artist"]
        XCTAssertTrue(artist.appears(within: 5))
        assertFocused(artist)
        XCUIRemote.shared.press(.select)
        let album = app.buttons["music-album-demo-album"]
        XCTAssertTrue(album.appears(within: 5))
        assertFocused(album)
        XCUIRemote.shared.press(.select)
        let playAll = app.buttons["music-play-all"]
        XCTAssertTrue(playAll.appears(within: 5))
        let playAllCell = app.cells.containing(.button, identifier: "music-play-all").firstMatch
        assertFocused(playAllCell)
        XCUIRemote.shared.press(.select)
        let playing = app.staticTexts["music-now-playing"]
        XCTAssertTrue(playing.appears(within: 10))
        XCTAssertEqual(playing.label, "First Light")
        let pause = app.buttons["music-play-pause"]
        assertFocused(pause)
        let start = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        start.lifetime = .keepAlways
        add(start)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(pause.label.contains("Play"))
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(pause.label.contains("Pause"))
        XCUIRemote.shared.press(.right)
        let next = app.buttons["music-next"]
        assertFocused(next)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(playing.label, "Open Sky")
        let shuffle = app.buttons["music-shuffle"]
        for _ in 0..<3 where !shuffle.hasFocus {
            // The highlight moves to whichever option is closest.
            XCUIRemote.shared.press(app.buttons["music-play-pause"].hasFocus || next.hasFocus ? .down : .left)
            waitBriefly(for: shuffle)
        }
        assertFocused(shuffle)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Shuffle: On"].appears(within: 5) || shuffle.label.contains("On"))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(playAll.appears(within: 5))
        assertFocused(playAllCell)
    }

    @MainActor
    func testMusicOpensAllSongs() {
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        moveDownUntilFocused(app.buttons["browse-library-demo-library"])
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["browse-library-demo-music-library"])
        XCUIRemote.shared.press(.select)
        let songs = app.buttons["music-songs"]
        XCTAssertTrue(app.buttons["music-home-demo-album"].appears(within: 5))
        moveDownUntilFocused(songs)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["First Light"].appears(within: 5))
    }
}
