import CoreImage
import XCTest

/// Finding a library, signing in, and help.
final class ConnectionUITests: TVTestCase {
    @MainActor
    func testHelpAndPrivacyBeforeAndAfterSignIn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        let help = app.buttons["helpAndPrivacyButton"]
        moveDownUntilFocused(help)
        XCUIRemote.shared.press(.select)

        let support = app.images["helpCode-support"]
        let privacy = app.images["helpCode-privacy"]
        XCTAssertTrue(support.appears(within: 10))
        XCTAssertTrue(privacy.exists)
        XCTAssertEqual(try decodedCode(support), "https://benbaran.github.io/easyfin/#support")
        XCTAssertEqual(try decodedCode(privacy), "https://benbaran.github.io/easyfin/privacy.html")
        XCTAssertFalse(app.staticTexts["https://benbaran.github.io/easyfin/privacy.html"].exists)
        let details = app.buttons["helpDetailsButton"]
        moveDownUntilFocused(details)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["helpAddress-privacy"].appears(within: 5))
        XCUIRemote.shared.press(.menu)

        moveUpUntilFocused(server)
        XCUIRemote.shared.press(.select)
        focusHomeTab(in: app)
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        assertFocused(app.buttons["Profile"])
        let helpCell = app.cells.containing(.button, identifier: "helpAndPrivacyButton").firstMatch
        moveDownUntilFocused(helpCell)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.images["helpCode-support"].appears(within: 10))
        XCTAssertTrue(app.images["helpCode-privacy"].exists)
        XCUIRemote.shared.press(.menu)
    }

    @MainActor
    func testPreviouslyAttemptedDiscoveryStillFindsServer() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-ApplePersistenceIgnoreState", "YES",
            "-easyfin.initialDiscoveryAttempted.v2", "YES"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        XCTAssertTrue(app.staticTexts["Cinewisp"].exists)
        XCTAssertFalse(app.buttons["cancelProfileSetupButton"].exists)
        assertFocused(app.buttons["confirmDiscoveredServerButton"])
    }

    @MainActor
    func testCanEnterDetailsWhileDiscoveryContinues() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ui-testing-slow-discovery", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        let manual = app.buttons["manualDuringDiscoveryButton"]
        XCTAssertTrue(manual.appears(within: 5))
        assertFocused(manual)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields["serverAddressField"].appears(within: 5))
        let find = app.buttons["findServerButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 40), .completed)
        XCTAssertTrue(app.textFields["serverAddressField"].exists)
        XCTAssertFalse(app.buttons["confirmDiscoveredServerButton"].exists)
    }

    @MainActor
    func testDiscoveredServerIsRememberedAndRetriedAfterBeingUnavailable() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        app.terminate()

        app.launchArguments = [
            "-ui-testing", "-ui-testing-keep-saved-choices", "-ui-testing-server-unavailable",
            "-ApplePersistenceIgnoreState", "YES"
        ]
        app.launch()
        let find = app.buttons["findServerButton"]
        XCTAssertTrue(find.appears(within: 10))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["server-demo-server"].exists)
        XCTAssertFalse(app.buttons["confirmDiscoveredServerButton"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.terminate()

        app.launchArguments = [
            "-ui-testing", "-ui-testing-keep-saved-choices", "-ui-testing-no-local-discovery",
            "-ApplePersistenceIgnoreState", "YES"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
    }

    @MainActor
    func testIncompleteServerSetupExplainsNextStep() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing",
            "-ui-testing-incomplete-setup",
            "-ApplePersistenceIgnoreState",
            "YES"
        ]
        app.launch()

        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        assertFocused(server)
        XCUIRemote.shared.press(.select)

        let setupMessage = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'finish its initial setup'")
        ).firstMatch
        XCTAssertTrue(setupMessage.appears(within: 5))
    }

    @MainActor
    private func decodedCode(_ element: XCUIElement) throws -> String? {
        let detector = try XCTUnwrap(CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        // The code exists before it can be read: its screen is still appearing, and GitHub's simulators can show
        // the startup logo over everything for their first few minutes.
        let deadline = Date(timeIntervalSinceNow: 150)
        repeat {
            let image = try XCTUnwrap(element.screenshot().image.cgImage)
            let feature = detector.features(in: CIImage(cgImage: image)).first as? CIQRCodeFeature
            if let message = feature?.messageString {
                return message
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while Date() < deadline
        return nil
    }
}
