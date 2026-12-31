import XCTest

/// People who share this Apple TV.
final class ProfileUITests: TVTestCase {
    @MainActor
    func testCancellingProfileSetupReturnsToCurrentProfile() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        focusHomeTab(in: app)
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        assertFocused(app.buttons["Profile"])
        XCUIRemote.shared.press(.select)
        let addProfile = app.buttons["add-profile"]
        XCTAssertTrue(addProfile.appears(within: 10))
        let addProfileCell = app.cells.containing(.button, identifier: "add-profile").firstMatch
        moveDownUntilFocused(addProfileCell)
        XCUIRemote.shared.press(.select)

        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        let cancel = app.buttons["cancelProfileSetupButton"]
        XCTAssertTrue(cancel.appears(within: 5))
        assertFocused(server)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(server.waitForNonExistence(timeout: 15))
        XCTAssertTrue(cancel.appears(within: 5))
        moveDownUntilFocused(cancel)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(addProfile.appears(within: 5))
        XCTAssertTrue(app.buttons["profile-ui-test-user"].label.contains("Current"))
    }

    @MainActor
    func testProfilesCanBeOpenedAndRemovedWithTheRemote() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        focusHomeTab(in: app)
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        assertFocused(app.buttons["Profile"])
        moveDownUntilFocused(app.cells.containing(.button, identifier: "profile-ui-test-user").firstMatch)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["change-password"].appears(within: 5))
        XCTAssertFalse(app.buttons["change-picture"].exists)
        XCUIRemote.shared.press(.menu)

        let kids = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(kids.appears(within: 5))
        moveDownUntilFocused(kids)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["about-profile-ui-test-kids-user"])
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["remove-profile"].appears(within: 5))
        moveDownUntilFocused(app.cells.containing(.button, identifier: "remove-profile").firstMatch)
        XCUIRemote.shared.press(.select)
        let remove = app.alerts.buttons["Remove"].firstMatch
        XCTAssertTrue(remove.appears(within: 5))
        assertFocused(app.alerts.buttons["Cancel"].firstMatch)
        XCUIRemote.shared.press(.right)
        assertFocused(remove)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["add-profile"].appears(within: 5))
        XCTAssertFalse(kids.exists)
    }

    /// One press on "Change" would throw away a code that someone is typing on their phone.
    @MainActor
    func testTheSignInCodeHidesTheChangeButton() {
        continueAfterFailure = false
        let app = launchSignedInApp(extraArguments: ["-ui-testing-slow-profile-authentication"])
        focusHomeTab(in: app)
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        assertFocused(app.buttons["Profile"])
        moveDownUntilFocused(app.cells.containing(.button, identifier: "add-profile").firstMatch)
        XCUIRemote.shared.press(.select)
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        assertFocused(server)
        XCUIRemote.shared.press(.select)
        let code = app.buttons["quickConnectButton"]
        XCTAssertTrue(code.appears(within: 5))
        XCTAssertTrue(app.buttons["changeServerButton"].exists)
        assertFocused(code)
        XCUIRemote.shared.press(.select)
        let back = app.buttons["Back to sign-in"]
        XCTAssertTrue(back.appears(within: 5))
        XCTAssertFalse(app.buttons["changeServerButton"].exists)
        assertFocused(back)
    }
}
