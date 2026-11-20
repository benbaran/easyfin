import XCTest

final class ConnectionUITests: XCTestCase {
    @MainActor
    func testFirstOpenShowsDeterministicDiscoveredServer() throws {
        let app = launchApp()

        XCTAssertTrue(app.buttons["findServerButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["serverAddressField"].exists)
        XCTAssertTrue(app.buttons["server-ui-test-server"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualAddressLoginCompletes() throws {
        let app = launchApp()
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
        password.typeText("test-password")
        app.buttons["signInButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Search"].exists)
        XCTAssertTrue(app.tabBars.buttons["Account"].exists)
    }

    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing",
            "-ApplePersistenceIgnoreState",
            "YES"
        ]
        app.launch()
        return app
    }
}
