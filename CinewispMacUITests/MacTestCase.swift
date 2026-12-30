import XCTest

/// Shared helpers for the Mac UI tests.
@MainActor
class MacTestCase: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    func launchApp(signedIn: Bool = true, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The setting comes first. After another option, macOS takes "YES" for a file to open, and shows no window.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-ui-testing"] + (signedIn ? ["-ui-testing-signed-in"] : []) + arguments
        app.launch()
        if signedIn {
            XCTAssertTrue(app.windows["Home"].waitForExistence(timeout: 20))
        }
        return app
    }
}
