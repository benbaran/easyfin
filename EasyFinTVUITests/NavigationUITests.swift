import XCTest

final class NavigationUITests: XCTestCase {
    @MainActor
    func testHomePlaybackAndMenu() {
        let app = launchSignedInApp()

        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: resume
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 10))

        XCUIRemote.shared.press(.up)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(app.staticTexts["Choose a moment"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertFalse(app.staticTexts["Choose a moment"].exists)
        XCTAssertTrue(app.staticTexts["Demo playback"].exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: resume
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
    }

    @MainActor
    func testBrowseAndReturnWithRemote() {
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].waitForExistence(timeout: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.down)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: library
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["The Great Adventure"].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: library
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
    }

    @MainActor
    private func launchSignedInApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.select)
        return app
    }

    @MainActor
    private func focusHomeTab(in app: XCUIApplication) {
        let home = app.buttons["house.fill"]
        if !home.hasFocus {
            XCUIRemote.shared.press(.up)
        }
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: home
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
    }
}
