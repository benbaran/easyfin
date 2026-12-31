import XCTest

/// Shared helpers for the iPhone and iPad UI tests.
class UITestCase: XCTestCase {
    override func tearDown() async throws {
        // A test that fails halfway must not leave the device on its side for the next one.
        await MainActor.run {
            if XCUIDevice.shared.orientation != .portrait {
                XCUIDevice.shared.orientation = .portrait
            }
        }
        try await super.tearDown()
    }

    /// Turns the device on its side, and waits until the app has turned too.
    @MainActor
    func turnOnItsSide(_ app: XCUIApplication) {
        XCUIDevice.shared.orientation = .landscapeLeft
        let turned = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 10), .completed)
    }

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
        open(app)
        return app
    }

    /// GitHub's simulators sometimes don't get as far as starting the app. Anything that goes wrong in the app itself
    /// happens again the second time.
    @MainActor
    private func open(_ app: XCUIApplication) {
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { $0.compactDescription.contains("does not have a process ID") }
        XCTExpectFailure("The simulator didn't start the app.", options: options) {
            app.launch()
        }
        if app.state == .notRunning {
            app.launch()
        }
    }

    @MainActor
    func openProfile(in app: XCUIApplication) {
        let profile = app.buttons["profileButton"]
        if !profile.appears(within: 5) {
            // Only the main screens have the button.
            app.tabBars.buttons["Home"].tap()
        }
        XCTAssertTrue(profile.appears(within: 10))
        profile.tap()
        XCTAssertTrue(app.buttons["profileDoneButton"].appears(within: 5))
    }

    /// Rows below the bottom of the screen may not exist until they're scrolled into view.
    @MainActor
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        // A tap on a row at the very bottom would go to the home indicator instead.
        let lowest = app.frame.maxY - 60
        for _ in 0..<4 where !element.exists || !element.isHittable || element.frame.midY > lowest {
            app.swipeUp()
        }
        XCTAssertTrue(element.appears(within: 5))
        // While the screen is still gliding, a tap would only stop it.
        waitUntilStill(element)
    }

    @MainActor
    func closeVideo(in app: XCUIApplication) {
        showControls(in: app)
        app.buttons["Close player"].tap()
    }

    /// A video's controls leave by themselves after a few seconds. A tap on the picture brings them back.
    @MainActor
    func showControls(in app: XCUIApplication) {
        let close = app.buttons["Close player"]
        if !close.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            XCTAssertTrue(close.appears(within: 5))
        }
    }

    /// Opens a menu above a playing video. On a slow machine, the controls can leave just before the tap.
    @MainActor
    func openMenu(_ button: String, with choice: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 where !choice.exists {
            showControls(in: app)
            app.buttons[button].tap()
            _ = choice.appears(within: 5)
        }
        XCTAssertTrue(choice.exists)
    }

    @MainActor
    func waitUntilStill(_ element: XCUIElement) {
        var frame = CGRect.null
        for _ in 0..<20 where element.frame != frame {
            frame = element.frame
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
        }
    }

    @MainActor
    func typeText(
        _ text: String,
        into element: XCUIElement,
        app: XCUIApplication,
        expecting expected: String? = nil
    ) {
        // A keyboard can be on screen before this field is ready, so check the field itself.
        for _ in 0..<3 where !element.hasKeyboardFocus {
            element.tap()
            _ = app.keyboards.firstMatch.appears(within: 2)
            let focused = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "hasKeyboardFocus == true"),
                object: element
            )
            _ = XCTWaiter.wait(for: [focused], timeout: 3)
        }
        XCTAssertTrue(element.hasKeyboardFocus, "The field should be ready for typing")
        element.typeText(text)

        // On a slow machine, letters can still be arriving after `typeText` returns. Password fields show dots.
        let arrived = element.elementType == .secureTextField
            ? NSPredicate(format: "value.length >= %d", text.count)
            : NSPredicate(format: "value ENDSWITH %@", expected ?? text)
        if !arrived.evaluate(with: element) {
            let finished = XCTNSPredicateExpectation(predicate: arrived, object: element)
            _ = XCTWaiter.wait(for: [finished], timeout: 10)
        }
        XCTAssertTrue(arrived.evaluate(with: element), "The field should contain everything that was typed")
    }
}

extension XCUIElement {
    @MainActor
    var hasKeyboardFocus: Bool {
        value(forKey: "hasKeyboardFocus") as? Bool ?? false
    }

    /// Taps once this has stopped moving. A popup slides up when the keyboard opens, and a tap meanwhile can miss it.
    @MainActor
    func tapWhenStill() {
        var last = CGRect.null
        for _ in 0..<20 where last != frame {
            last = frame
            Thread.sleep(forTimeInterval: 0.2)
        }
        tap()
    }
}
