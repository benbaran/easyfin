import XCTest

/// Shared helpers for the Mac UI tests.
@MainActor
class MacTestCase: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    static func arguments(signedIn: Bool) -> [String] {
        // The setting comes first. After another option, macOS takes "YES" for a file to open, and shows no window.
        ["-ApplePersistenceIgnoreState", "YES", "-ui-testing"] + (signedIn ? ["-ui-testing-signed-in"] : [])
    }

    func launchApp(signedIn: Bool = true, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = Self.arguments(signedIn: signedIn) + arguments
        app.launchOnAnyMachine()
        if signedIn {
            XCTAssertTrue(app.windows["Home"].waitForExistence(timeout: 20))
        }
        return app
    }

    /// The window opens with the page that was used last, perhaps by another test.
    func openWatchingSettings(in app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        let page = app.toolbars.buttons["Watching"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        page.click()
        XCTAssertTrue(app.windows["Watching"].waitForExistence(timeout: 10))
    }
}
