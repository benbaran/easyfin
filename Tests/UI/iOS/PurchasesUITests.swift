import XCTest

/// The free trial, and the purchase after it.
final class PurchasesUITests: UITestCase {
    @MainActor
    func testTheTrialIsExplainedBeforeTheFirstVideo() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-trial-new"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        XCTAssertFalse(app.buttons["trial-reminder"].exists)
        movie.tap()

        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        XCTAssertTrue(app.staticTexts["Try Cinewisp free for 30 days"].exists)
        // Apple wants the length, what stops, and the price before a trial starts.
        let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'stops until you buy the app for $1.99'"))
        XCTAssertTrue(explanation.firstMatch.exists)
        attachScreenshot(of: app, named: "offer-new")
        app.buttons["closeOfferButton"].tap()
        XCTAssertTrue(movie.appears(within: 5))

        movie.tap()
        XCTAssertTrue(start.appears(within: 5))
        start.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testBlockedPurchasesAreExplained() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-trial-new", "-ui-testing-purchases-blocked"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.tap()
        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        start.tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Purchases are turned off on this device'"))
        XCTAssertTrue(message.firstMatch.appears(within: 5))
        XCTAssertTrue(start.isEnabled)
        attachScreenshot(of: app, named: "offer-blocked")
        app.buttons["closeOfferButton"].tap()
        XCTAssertTrue(movie.appears(within: 5))
    }

    @MainActor
    func testATrialThatDoesNotStartIsExplained() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-trial-new", "-ui-testing-purchases-unfinished"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.tap()
        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        start.tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "The free trial hasn't started."))
        XCTAssertTrue(message.firstMatch.appears(within: 5))
        XCTAssertTrue(start.isEnabled)
        attachScreenshot(of: app, named: "offer-unfinished")
    }

    @MainActor
    func testAfterTheTrialTheAppCanBeBought() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: [
            "-ui-testing-trial-ended", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.tap()
        let buy = app.buttons["buyButton"]
        XCTAssertTrue(buy.appears(within: 5))
        XCTAssertEqual(buy.label, "Buy for $1.99")
        attachScreenshot(of: app, named: "offer-ended-largest-text")
        scrollTo(buy, in: app)
        buy.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testTheLastDaysAreMentionedUntilTheAppIsBought() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-trial-ending"])
        let reminder = app.buttons["trial-reminder"]
        XCTAssertTrue(reminder.appears(within: 10))
        XCTAssertEqual(reminder.label, "3 days left in your free trial")
        attachScreenshot(of: app, named: "offer-reminder")
        reminder.tap()
        XCTAssertTrue(app.buttons["buyButton"].appears(within: 5))
        app.buttons["closeOfferButton"].tap()

        openProfile(in: app)
        let buy = app.buttons["profileBuyButton"]
        scrollTo(buy, in: app)
        attachScreenshot(of: app, named: "offer-profile")
        buy.tap()
        XCTAssertTrue(buy.waitForNonExistence(timeout: 15))
        app.buttons["profileDoneButton"].tap()
        XCTAssertTrue(reminder.waitForNonExistence(timeout: 15))
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
