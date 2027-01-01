import XCTest

final class PhotographUITests: TVTestCase {
    @MainActor
    func testPhotographsOfEveryMainScreen() throws {
        try requirePhotographs()
        continueAfterFailure = false
        var app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        photograph("01-connect")
        app.terminate()

        app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        photograph("02-home")
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["heroDetailsButton"])
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["addToPlaylistButton"].appears(within: 10))
        photograph("03-movie-page")
        XCUIRemote.shared.press(.menu)
        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(show.appears(within: 5))
        moveDownUntilFocused(show)
        photograph("04-home-posters")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Play Season 2, Episode 4"].appears(within: 10))
        photograph("05-series-page")
        XCUIRemote.shared.press(.menu)
        assertFocused(show)

        XCUIRemote.shared.press(.menu)
        focusHomeTab(in: app)
        for name in ["06-browse", "07-my-lists", "08-search", "09-profile"] {
            XCUIRemote.shared.press(.right)
            photograph(name)
        }
        for _ in 0..<3 { XCUIRemote.shared.press(.left) }
        let movies = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(movies.appears(within: 5))
        moveDownUntilFocused(movies)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["The Great Adventure"].appears(within: 10))
        photograph("10-library")
        app.terminate()

        app = launchSignedInApp(extraArguments: ["-ui-testing-trial-new"])
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.select)
        assertFocused(app.buttons["startTrialButton"])
        photograph("11-offer")
    }
}
