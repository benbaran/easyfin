import UIKit
import XCTest

final class ProfileUITests: UITestCase {
    @MainActor
    func testVideoQualityIsExplainedAndRemembered() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        chooseVideoQuality("Save Data", explanation: "Uses less data everywhere", in: app)
        app.terminate()
        app.launchArguments.append("-ui-testing-keep-saved-choices")
        app.launch()
        chooseVideoQuality("Automatic", replacing: "Save Data", explanation: "Best picture on Wi-Fi", in: app)
    }

    @MainActor
    private func chooseVideoQuality(
        _ title: String,
        replacing current: String? = nil,
        explanation: String,
        in app: XCUIApplication
    ) {
        openProfile(in: app)
        let picker = app.buttons["video-quality-picker"]
        XCTAssertTrue(picker.appears(within: 5))
        if let current {
            XCTAssertTrue("\(picker.label) \(picker.value ?? "")".contains(current))
        }
        picker.tap()
        let choice = app.buttons[title]
        XCTAssertTrue(choice.appears(within: 5))
        choice.tap()
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", explanation)).firstMatch
        XCTAssertTrue(text.appears(within: 5))
    }

    @MainActor
    func testSigningInAnotherDeviceWithItsCode() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        app.buttons["approve-device"].tap()
        let code = app.textFields["deviceCodeField"]
        XCTAssertTrue(code.appears(within: 5))
        let approve = app.buttons["approveDeviceButton"]
        XCTAssertFalse(approve.isEnabled)
        code.typeText("000000")
        attachScreenshot(named: "typed")
        approve.tap()
        let problem = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'code didn'")).firstMatch
        XCTAssertTrue(problem.appears(within: 5))
        code.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "123456")
        let signedIn = app.staticTexts["Signed In"]
        // The keyboard can slide in just then and move the button away from the tap.
        for _ in 0..<3 where !signedIn.exists {
            approve.tap()
            _ = signedIn.appears(within: 3)
        }
        XCTAssertTrue(signedIn.exists)
        attachScreenshot(named: "done")
    }

    @MainActor
    func testScanningAnotherDeviceAsksBeforeSigningItIn() throws {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["profileButton"].appears(within: 10))
        // Opened the way the Camera app does it: on iOS 18, app.open starts the app without passing on the link.
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "easyfin://approve?code=123456")))
        let approve = app.buttons["approveDeviceButton"]
        XCTAssertTrue(approve.appears(within: 10))
        XCTAssertFalse(app.staticTexts["Signed In"].exists)
        attachScreenshot(named: "scanned")
        approve.tap()
        XCTAssertTrue(app.staticTexts["Signed In"].appears(within: 5))
    }

    @MainActor
    func testInvitingSomeone() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        let invite = app.buttons["invite-someone"]
        XCTAssertTrue(invite.appears(within: 5))
        invite.tap()
        let name = app.textFields["inviteNameField"]
        XCTAssertTrue(name.appears(within: 5))
        let create = app.buttons["createInvitationButton"]
        XCTAssertFalse(create.isEnabled)
        typeText("Sam/Lee", into: name, app: app)
        create.tap()
        let problem = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'name can'")).firstMatch
        XCTAssertTrue(problem.appears(within: 5))
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4), into: name, app: app, expecting: "Sam")
        attachScreenshot(named: "invite-name")
        create.tap()

        let send = app.buttons["sendInvitationButton"]
        XCTAssertTrue(send.appears(within: 5))
        XCTAssertTrue(app.staticTexts["Sam's invitation is ready"].exists)
        attachScreenshot(named: "invite-ready")
        let waiting = app.buttons["waiting-Sam"]
        XCTAssertTrue(waiting.exists)
        waiting.tap()
        let cancel = app.buttons["Cancel Invitation"]
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()
        XCTAssertTrue(app.alerts.buttons["Cancel Invitation"].appears(within: 5))
        app.alerts.buttons["Cancel Invitation"].tap()
        XCTAssertTrue(name.appears(within: 5))
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testRemovingSomeoneWhoJoined() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        let invite = app.buttons["invite-someone"]
        XCTAssertTrue(invite.appears(within: 5))
        XCTAssertFalse(app.buttons["ask-to-delete-account"].exists)
        invite.tap()
        let guest = app.buttons["joined-Alex"]
        XCTAssertTrue(guest.appears(within: 5))
        guest.tap()
        let remove = app.buttons["Remove from Library"]
        XCTAssertTrue(remove.appears(within: 5))
        attachScreenshot(named: "joined")
        remove.tap()
        XCTAssertTrue(app.alerts["Remove Alex from Home Theater?"].appears(within: 5))
        attachScreenshot(named: "remove-guest")
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(guest.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAGuestCanAskToHaveTheirAccountDeleted() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-guest"])
        openProfile(in: app)
        let ask = app.buttons["ask-to-delete-account"]
        scrollTo(ask, in: app)
        attachScreenshot(named: "guest")
        ask.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].appears(within: 10))
    }

    @MainActor
    func testInvitingExplainsWhoCan() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-guest"])
        openProfile(in: app)
        let invite = app.buttons["invite-someone"]
        XCTAssertTrue(invite.appears(within: 5))
        invite.tap()
        XCTAssertTrue(app.staticTexts["This profile can't invite people"].appears(within: 5))
        XCTAssertFalse(app.textFields["inviteNameField"].exists)
        attachScreenshot(named: "cannot-invite")
    }

    @MainActor
    func testInvitingCanTryAgainWhenTheLibraryDoesNotAnswer() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-unknown-permission"])
        openProfile(in: app)
        let invite = app.buttons["invite-someone"]
        XCTAssertTrue(invite.appears(within: 5))
        // Nobody may be told that they're only a guest.
        XCTAssertFalse(app.buttons["ask-to-delete-account"].exists)
        invite.tap()
        let retry = app.buttons["Try Again"]
        XCTAssertTrue(retry.appears(within: 5))
        attachScreenshot(named: "no-answer")
        retry.tap()
        XCTAssertTrue(retry.appears(within: 5))
    }

    /// What the invitation page's button opens, for Sam and the library in Demo Mode.
    private static let invitationLink = "easyfin://invite?code="
        + Data(#"{"a":["http://jellyfin.test:8096"],"i":"demo-server","l":"Home Theater","p":"temporary","u":"Sam"}"#.utf8)
        .base64EncodedString().replacingOccurrences(of: "=", with: "")

    @MainActor
    func testJoiningWithAnInvitation() throws {
        continueAfterFailure = false
        let app = launchApp()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: Self.invitationLink)))
        let password = app.secureTextFields["newPasswordField"]
        XCTAssertTrue(password.appears(within: 10))
        let join = app.buttons["joinButton"]
        XCTAssertFalse(join.isEnabled)
        typeText("popcorn", into: password, app: app)
        typeText("popcorn", into: app.secureTextFields["repeatPasswordField"], app: app)
        join.tap()
        XCTAssertTrue(app.staticTexts["That password is too short."].appears(within: 5))
        attachScreenshot(named: "join")
        // Tapping into a password field and typing starts it over.
        typeText("popcorn time", into: password, app: app)
        typeText("popcorn time", into: app.secureTextFields["repeatPasswordField"], app: app)
        join.tap()
        XCTAssertTrue(app.buttons["profileButton"].appears(within: 10))
        openProfile(in: app)
        XCTAssertTrue(app.staticTexts["Sam"].exists)
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testHelpDoesNotInterruptPendingSignIn() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-slow-profile-authentication"])
        openProfile(in: app)
        let addProfile = app.buttons["add-profile"]
        XCTAssertTrue(addProfile.appears(within: 10))
        addProfile.tap()
        app.buttons["confirmDiscoveredServerButton"].tap()
        app.buttons["moreSignInOptionsButton"].tap()
        app.buttons["quickConnectButton"].tap()
        XCTAssertTrue(app.staticTexts["Enter this code on another device"].appears(within: 5))
        app.scrollViews.buttons["helpAndPrivacyButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["helpLink-support"].appears(within: 5))
        app.buttons["helpDoneButton"].tap()
        XCTAssertTrue(addProfile.appears(within: 15))
    }

    @MainActor
    func testCancellingProfileSetupKeepsCurrentProfileDuringQuickConnect() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-slow-profile-authentication"])
        openProfile(in: app)
        let current = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(current.appears(within: 10))
        current.tap()
        // Home opens for the person who was chosen.
        openProfile(in: app)
        XCTAssertTrue(current.label.contains("Current"))

        let addProfile = app.buttons["add-profile"]
        addProfile.tap()
        let cancel = app.buttons["cancelProfileSetupButton"]
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()
        XCTAssertTrue(addProfile.appears(within: 5))
        XCTAssertTrue(current.label.contains("Current"))

        addProfile.tap()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 5))
        server.tap()
        XCTAssertTrue(cancel.appears(within: 5))
        app.buttons["moreSignInOptionsButton"].tap()
        app.buttons["quickConnectButton"].tap()
        XCTAssertTrue(app.staticTexts["Enter this code on another device"].appears(within: 5))
        cancel.tap()
        XCTAssertTrue(addProfile.appears(within: 5))
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT label CONTAINS 'Current'"), object: current)
        changed.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 14), .completed)
        XCTAssertTrue(current.label.contains("Current"))
    }

    @MainActor
    func testCancellingProfileSetupStopsPendingPasswordSignIn() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-slow-profile-authentication"])
        openProfile(in: app)
        let current = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(current.appears(within: 10))
        current.tap()
        // Home opens for the person who was chosen.
        openProfile(in: app)
        XCTAssertTrue(current.label.contains("Current"))

        app.buttons["add-profile"].tap()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 5))
        server.tap()
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.appears(within: 5))
        typeText("Another Viewer", into: username, app: app)
        typeText("test-password", into: app.secureTextFields["passwordField"], app: app)
        app.buttons["signInButton"].tap()
        app.buttons["cancelProfileSetupButton"].tap()
        XCTAssertTrue(app.buttons["add-profile"].appears(within: 5))
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT label CONTAINS 'Current'"), object: current)
        changed.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 14), .completed)
        XCTAssertTrue(current.label.contains("Current"))
    }

    @MainActor
    func testSwitchingProfilesClosesThePreviousPersonsPages() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.appears(within: 10))
        typeText("Demo", into: field, app: app)
        // The keyboard covers the tabs.
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        openProfile(in: app)
        app.buttons["profile-ui-test-kids-user"].tap()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        app.tabBars.buttons["Search"].tap()
        XCTAssertTrue(field.appears(within: 10))
        XCTAssertFalse((field.value as? String ?? "").contains("Demo"))
    }

    @MainActor
    func testIPadProfileSwitch() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("This test verifies iPad profile switching.")
        }
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        openProfile(in: app)
        let kidsProfile = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(kidsProfile.appears(within: 5))
        kidsProfile.tap()
        openProfile(in: app)
        XCTAssertTrue(kidsProfile.staticTexts["Current"].appears(within: 5))
    }

    @MainActor
    func testAnAddressForWatchingAwayFromHomeCanBeAddedAndRemoved() {
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        let away = app.buttons["away-address"]
        scrollTo(away, in: app)
        away.tap()
        let field = app.textFields["away-address-field"]
        XCTAssertTrue(field.appears(within: 5))
        field.tap()
        field.typeText("away.example.com")
        app.buttons["away-address-save"].tap()
        XCTAssertTrue(app.staticTexts["Ready to use away from home"].appears(within: 5))
        app.buttons["Remove This Address"].tap()
        XCTAssertTrue(field.appears(within: 5))
    }

    @MainActor
    func testRejectedSavedSignInReturnsToSignInWithExplanation() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-session-expired"])

        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'signed out'")
        ).firstMatch.appears(within: 10))
        XCTAssertTrue(app.staticTexts["Please sign in again"].exists)
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)

        signInWithQuickConnect(app)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
    }

    @MainActor
    func testSigningOutReturnsToWorkingSignIn() {
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        XCTAssertTrue(app.buttons["add-profile"].appears(within: 10))
        scrollTo(app.buttons["Sign Out of All Profiles"], in: app)
        app.buttons["Sign Out of All Profiles"].tap()
        app.alerts.buttons["Sign Out"].tap()
        signInWithQuickConnect(app)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
    }

    @MainActor
    func testASharedDeviceAsksWhoIsWatching() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-choose-profile"])
        XCTAssertTrue(app.staticTexts["Who's watching?"].appears(within: 10))
        let kids = app.buttons["choose-profile-ui-test-kids-user"]
        XCTAssertTrue(app.buttons["choose-profile-ui-test-user"].exists)
        kids.tap()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        openProfile(in: app)
        let current = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(current.appears(within: 5))
        XCTAssertTrue(current.label.contains("Current"))
    }

    @MainActor
    func testChangingAPassword() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        app.buttons["profile-ui-test-user"].tap()
        let change = app.buttons["change-password"]
        XCTAssertTrue(change.appears(within: 5))
        XCTAssertTrue(app.buttons["change-picture"].exists)
        change.tap()
        let save = app.buttons["save-password"]
        XCTAssertTrue(save.appears(within: 5))
        XCTAssertFalse(save.isEnabled)
        enter("wrong", new: "long enough", repeated: "long enough", in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your current password'"))
            .firstMatch.appears(within: 5))
        let current = app.secureTextFields["current-password-field"]
        current.tap()
        // Tapping a password again selects nothing, but typing replaces what's hidden there.
        current.typeText("right\n")
        app.secureTextFields["new-password-field"].typeText("\n")
        app.secureTextFields["repeat-password-field"].typeText("\n")
        XCTAssertTrue(app.staticTexts["Your password is changed"].appears(within: 5))
    }

    @MainActor
    private func enter(_ current: String, new: String, repeated: String, in app: XCUIApplication) {
        let field = app.secureTextFields["current-password-field"]
        field.tap()
        field.typeText("\(current)\n")
        app.secureTextFields["new-password-field"].typeText("\(new)\n")
        app.secureTextFields["repeat-password-field"].typeText("\(repeated)\n")
    }

    @MainActor
    func testSomeoneElsesProfileCanBeSeenMovedAndRemoved() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openProfile(in: app)
        app.buttons["about-profile-ui-test-kids-user"].tap()
        let details = app.buttons["profile-details"]
        XCTAssertTrue(details.appears(within: 5))
        XCTAssertTrue(app.navigationBars["Kids"].exists)
        // Addresses only show for people who ask.
        XCTAssertFalse(app.buttons["change-address"].exists)
        details.tap()
        let change = app.buttons["change-address"]
        scrollTo(change, in: app)
        change.tap()
        let field = app.textFields["new-address-field"]
        XCTAssertTrue(field.appears(within: 5))
        typeText("moved.example.com", into: field, app: app)
        let save = app.buttons["new-address-save"]
        // On iPad, the window moves up when the keyboard appears.
        waitUntilStill(save)
        save.tap()
        XCTAssertTrue(app.staticTexts["https://moved.example.com"].appears(within: 5))

        let remove = app.buttons["remove-profile"]
        scrollTo(remove, in: app)
        remove.tap()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(app.buttons["add-profile"].appears(within: 5))
        XCTAssertFalse(app.buttons["profile-ui-test-kids-user"].exists)
        XCTAssertTrue(app.buttons["profile-ui-test-user"].label.contains("Current"))
    }
}
