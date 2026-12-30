import XCTest

final class PhotographUITests: UITestCase {
    @MainActor
    func testPhotographsOfEveryMainScreen() throws {
        try photographEveryMainScreen()
    }

    @MainActor
    func testIPadPhotographsOfEveryMainScreen() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("An iPhone has its own pictures.")
        }
        try photographEveryMainScreen()
    }

    @MainActor
    private func photographEveryMainScreen() throws {
        try requirePhotographs()
        continueAfterFailure = false
        var app = launchApp()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        photograph("01-connect")
        app.buttons["confirmDiscoveredServerButton"].tap()
        XCTAssertTrue(app.buttons["moreSignInOptionsButton"].appears(within: 5))
        photograph("02-sign-in")
        app.terminate()

        app = launchApp(signedIn: true)
        photographTitles(in: app)
        photographTabs(in: app)
        photographMusic(in: app)
        app.terminate()

        app = launchApp(signedIn: true, extraArguments: ["-ui-testing-trial-new"])
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.buttons["startTrialButton"].appears(within: 5))
        photograph("15-offer")
    }

    @MainActor
    private func photographTitles(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        photograph("03-home")
        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
        photograph("04-player")
        closeVideo(in: app)
        for (number, title) in [("05", "movie"), ("06", "series")] {
            let poster = app.buttons["recently-added-demo-\(title)"]
            scrollTo(poster, in: app)
            poster.tap()
            XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
            photograph("\(number)-\(title)-page")
            app.navigationBars.buttons["Home"].firstMatch.tap()
            XCTAssertTrue(poster.appears(within: 5))
        }
    }

    @MainActor
    private func photographTabs(in app: XCUIApplication) {
        app.buttons["Browse"].firstMatch.tap()
        let movies = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(movies.appears(within: 5))
        photograph("07-browse")
        movies.tap()
        XCTAssertTrue(app.buttons["filterMenuButton"].appears(within: 5))
        photograph("08-library")
        app.navigationBars.buttons["Browse"].firstMatch.tap()

        app.buttons["My Lists"].firstMatch.tap()
        XCTAssertTrue(app.buttons["new-playlist-button"].appears(within: 5))
        photograph("09-my-lists")

        app.buttons["Search"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Suggestions"].appears(within: 5))
        photograph("10-search")
        app.buttons["Home"].firstMatch.tap()
        openProfile(in: app)
        photograph("11-profile")
        app.buttons["profileDoneButton"].tap()
    }

    @MainActor
    private func photographMusic(in app: XCUIApplication) {
        app.buttons["Browse"].firstMatch.tap()
        let music = app.buttons["browse-library-demo-music-library"]
        XCTAssertTrue(music.appears(within: 5))
        music.tap()
        let album = app.buttons["music-home-demo-album"]
        XCTAssertTrue(album.appears(within: 5))
        photograph("12-music")
        album.tap()
        let song = app.buttons["music-song-demo-song-1"]
        XCTAssertTrue(song.appears(within: 5))
        photograph("13-album")
        song.tap()
        XCTAssertTrue(app.buttons["music-play-pause"].appears(within: 5))
        photograph("14-music-player")
    }
}
