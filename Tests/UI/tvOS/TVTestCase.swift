import XCTest

/// Shared helpers for the Apple TV UI tests, which use the remote like a person would.
class TVTestCase: XCTestCase {
    @MainActor
    func launchSignedInApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"] + extraArguments
        app.launch()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        assertFocused(server)
        XCUIRemote.shared.press(.select)
        return app
    }

    @MainActor
    func focusHomeTab(in app: XCUIApplication) {
        let home = app.buttons["Home"]
        if !home.hasFocus {
            XCUIRemote.shared.press(.up)
        }
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: home
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 15), .completed)
    }

    @MainActor
    func assertFocused(_ element: XCUIElement) {
        if element.exists && element.hasFocus { return }
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 15), .completed, "Expected focus on \(element.identifier)")
    }

    /// Focus moves shortly after a press. Checking too early sends an extra press that overshoots the target.
    @MainActor
    func waitBriefly(for element: XCUIElement) {
        let deadline = Date(timeIntervalSinceNow: 0.5)
        while !element.hasFocus && Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    @MainActor
    func moveDownUntilFocused(_ element: XCUIElement) {
        for _ in 0..<10 {
            if element.hasFocus { return }
            XCUIRemote.shared.press(.down)
            waitBriefly(for: element)
        }
        assertFocused(element)
    }

    @MainActor
    func moveUpUntilFocused(_ element: XCUIElement) {
        for _ in 0..<6 {
            if element.hasFocus { return }
            XCUIRemote.shared.press(.up)
            waitBriefly(for: element)
        }
        assertFocused(element)
    }
}
