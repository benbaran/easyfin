import XCTest

final class ConnectionUITests: XCTestCase {
    @MainActor
    func testFirstOpenShowsDeterministicDiscoveredServer() throws {
        let app = launchApp()

        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["serverAddressField"].exists)
        XCTAssertTrue(app.buttons["rejectDiscoveredServerButton"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.buttons["showServerDetailsButton"].tap()
        XCTAssertTrue(app.alerts["Connection details"].staticTexts["http://jellyfin.test:8096"].exists)
    }

    @MainActor
    func testRejectingDiscoveredServerShowsAdvancedConnectionOptions() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()

        XCTAssertTrue(app.textFields["serverAddressField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["findServerButton"].exists)
    }

    @MainActor
    func testManualAddressLoginCompletes() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()
        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.staticTexts["Sign in to Home Theater"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["moreSignInOptionsButton"].exists)
        XCTAssertFalse(app.buttons["quickConnectButton"].exists)
        XCTAssertFalse(app.buttons["changeServerButton"].exists)
        XCTAssertTrue(app.navigationBars.buttons["Connect"].exists)
        app.buttons["moreSignInOptionsButton"].tap()
        XCTAssertTrue(app.buttons["quickConnectButton"].exists)
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        typeText("Viewer", into: username, app: app)
        let password = app.secureTextFields["passwordField"]
        typeText("test-password", into: password, app: app)
        app.buttons["signInButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Search"].exists)
        XCTAssertTrue(app.tabBars.buttons["Account"].exists)
        XCTAssertTrue(app.staticTexts["Continue Watching"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].exists)
        XCTAssertTrue(app.staticTexts["12m left"].exists)
        XCTAssertTrue(app.staticTexts["Next Up"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["next-up-demo-episode"].exists)
        XCTAssertTrue(app.staticTexts["The Great Story · S2 E4"].exists)
        XCTAssertTrue(app.staticTexts["Recently Added"].exists)
        XCTAssertTrue(app.staticTexts["Recommended for You"].exists)
        XCTAssertTrue(app.staticTexts["Collections"].exists)
        XCTAssertTrue(app.buttons["see-all-recent"].exists)
        XCTAssertTrue(app.buttons["collection-demo-collection"].exists)
        XCTAssertTrue(app.staticTexts["Playlists"].exists)
        XCTAssertTrue(app.buttons["playlist-demo-playlist"].waitForExistence(timeout: 5))
        app.buttons["playlist-demo-playlist"].tap()
        XCTAssertTrue(app.buttons["play-all-playlist"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The Great Adventure"].exists)
        XCTAssertTrue(app.staticTexts["A New Beginning"].exists)
        app.navigationBars.buttons["Home"].tap()

        app.buttons["new-playlist-button"].tap()
        let playlistName = app.textFields["playlistNameField"]
        XCTAssertTrue(playlistName.waitForExistence(timeout: 5))
        typeText("Road Trip", into: playlistName, app: app)
        app.buttons["savePlaylistButton"].tap()
        XCTAssertTrue(app.staticTexts["Road Trip"].waitForExistence(timeout: 5))

        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["trackMenuButton"].exists)
        XCTAssertTrue(app.otherElements["airPlayButton"].exists)
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Playback Speed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Subtitles"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).tap()
        XCTAssertTrue(app.buttons["chaptersButton"].exists)
        XCTAssertTrue(app.buttons["skipSegmentButton"].exists)
        app.buttons["chaptersButton"].tap()
        XCTAssertTrue(app.staticTexts["Choose a moment"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The journey begins"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Close player"].tap()

        for _ in 0..<3 {
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["library-demo-library"].waitForExistence(timeout: 10))
        app.buttons["library-demo-library"].tap()
        XCTAssertTrue(app.buttons["filterMenuButton"].waitForExistence(timeout: 5))
        app.buttons["filterMenuButton"].tap()
        XCTAssertTrue(app.buttons["Favorites Only"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Collections Only"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).tap()
        XCTAssertTrue(app.staticTexts["The Great Adventure"].waitForExistence(timeout: 5))
        app.staticTexts["The Great Adventure"].tap()
        XCTAssertTrue(app.buttons["itemActionsButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["People"].exists)
        XCTAssertTrue(app.staticTexts["You might also like"].exists)
        app.buttons["itemActionsButton"].tap()
        XCTAssertTrue(app.buttons["Mark Watched"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["addToPlaylistButton"].exists)
        app.buttons["addToPlaylistButton"].tap()
        XCTAssertTrue(app.buttons["pick-playlist-demo-playlist"].waitForExistence(timeout: 5))
        app.buttons["pick-playlist-demo-playlist"].tap()
        app.buttons["itemActionsButton"].tap()
        XCTAssertTrue(app.buttons["Mark Watched"].waitForExistence(timeout: 5))
        app.buttons["Mark Watched"].tap()
        app.buttons["itemActionsButton"].tap()
        XCTAssertTrue(app.buttons["Mark Unwatched"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Remove Favorite"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).tap()

        app.tabBars.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["profile-ui-test-user"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["profile-ui-test-kids-user"].exists)
        XCTAssertTrue(app.buttons["add-profile"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.buttons["profile-ui-test-kids-user"].tap()
        XCTAssertFalse(app.buttons["profile-ui-test-kids-user"].isEnabled)
        app.buttons["add-profile"].tap()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRejectedLoginShowsActionableError() throws {
        let app = launchApp(failingLogin: true)
        XCTAssertTrue(app.buttons["rejectDiscoveredServerButton"].waitForExistence(timeout: 5))
        app.buttons["rejectDiscoveredServerButton"].tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        typeText("Viewer", into: username, app: app)
        let password = app.secureTextFields["passwordField"]
        typeText("wrong-password", into: password, app: app)
        app.buttons["signInButton"].tap()

        XCTAssertTrue(app.staticTexts["We couldn't sign you in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Check your username'")
        ).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Quick Connect'")
        ).firstMatch.exists)
    }

    @MainActor
    func testNativeBackNavigationReturnsToServerSetup() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()
        XCTAssertTrue(app.staticTexts["Sign in to Home Theater"].waitForExistence(timeout: 5))

        let backButton = app.navigationBars.buttons["Connect"]
        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        backButton.tap()

        XCTAssertTrue(app.textFields["serverAddressField"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func launchApp(failingLogin: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = [
            "-ui-testing",
            "-ApplePersistenceIgnoreState",
            "YES"
        ]
        if failingLogin {
            arguments.append("-ui-testing-login-failure")
        }
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private func typeText(
        _ text: String,
        into element: XCUIElement,
        app: XCUIApplication
    ) {
        element.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) {
            element.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2))
        }
        element.typeText(text)
    }
}
