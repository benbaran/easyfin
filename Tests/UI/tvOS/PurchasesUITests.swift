import XCTest

/// The free trial and the purchase.
final class PurchasesUITests: TVTestCase {
    @MainActor
    func testBlockedPurchasesAreExplained() {
        let app = launchSignedInApp(extraArguments: ["-ui-testing-trial-new", "-ui-testing-purchases-blocked"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        assertFocused(movie)
        XCUIRemote.shared.press(.select)
        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        assertFocused(start)
        XCUIRemote.shared.press(.select)
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Purchases are turned off on this device'"))
        XCTAssertTrue(message.firstMatch.appears(within: 5))
        assertFocused(start)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "offer-blocked"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testTheTrialStartsWithTheFirstVideo() {
        let app = launchSignedInApp(extraArguments: ["-ui-testing-trial-new"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        assertFocused(movie)
        XCUIRemote.shared.press(.select)
        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        assertFocused(start)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "offer-new"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        // The Back button closes the offer, and nothing plays.
        XCUIRemote.shared.press(.menu)
        assertFocused(movie)
        XCUIRemote.shared.press(.select)
        assertFocused(start)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(start.waitForNonExistence(timeout: 15))
        XCTAssertFalse(movie.isHittable)
    }
}
