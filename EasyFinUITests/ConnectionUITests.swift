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
        serverAddress.tap()
        serverAddress.typeText("jellyfin.test")
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.otherElements["selectedServerRow"].waitForExistence(timeout: 5)
            || app.staticTexts["Continue with Home Theater"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["changeServerButton"].exists)
        XCTAssertTrue(app.staticTexts["Sign in to continue"].exists)
        XCTAssertFalse(app.staticTexts["Your sign-in method is next."].exists)
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        username.tap()
        username.typeText("Viewer")
        let password = app.secureTextFields["passwordField"]
        password.tap()
        password.typeText("test-password")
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

        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["trackMenuButton"].exists)
    }

    @MainActor
    func testRejectedLoginShowsActionableError() throws {
        let app = launchApp(failingLogin: true)
        XCTAssertTrue(app.buttons["rejectDiscoveredServerButton"].waitForExistence(timeout: 5))
        app.buttons["rejectDiscoveredServerButton"].tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        serverAddress.tap()
        serverAddress.typeText("jellyfin.test")
        app.buttons["continueButton"].tap()

        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        username.tap()
        username.typeText("Viewer")
        let password = app.secureTextFields["passwordField"]
        password.tap()
        password.typeText("wrong-password")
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
}
