import XCTest

/// Shared helpers for the iPhone and iPad UI tests.
class UITestCase: XCTestCase {
    @MainActor
    func signInWithQuickConnect(_ app: XCUIApplication) {
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 5))
        server.tap()
        let options = app.buttons["moreSignInOptionsButton"]
        XCTAssertTrue(options.appears(within: 5))
        options.tap()
        app.buttons["quickConnectButton"].tap()
    }

    @MainActor
    func launchApp(
        signedIn: Bool = false,
        failingLogin: Bool = false,
        extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = [
            "-ui-testing",
            "-ApplePersistenceIgnoreState",
            "YES"
        ]
        if signedIn {
            arguments.append("-ui-testing-signed-in")
        }
        if failingLogin {
            arguments.append("-ui-testing-login-failure")
        }
        arguments += extraArguments
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    func typeText(
        _ text: String,
        into element: XCUIElement,
        app: XCUIApplication
    ) {
        element.tap()
        if !app.keyboards.firstMatch.appears(within: 2) {
            element.tap()
            XCTAssertTrue(app.keyboards.firstMatch.appears(within: 2))
        }
        element.typeText(text)
    }
}

extension XCUIElement {
    /// `waitForExistence` pauses for about a second even when the element is already there.
    @MainActor
    func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }
}
