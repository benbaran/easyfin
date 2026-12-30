import UIKit
import XCTest

final class ConnectionUITests: UITestCase {
    @MainActor
    func testHelpUsesAccessibleToolbarAtLargestTextSize() {
        let app = launchApp(extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        let help = app.buttons["helpAndPrivacyButton"]
        XCTAssertTrue(help.appears(within: 10))
        if !help.isHittable { app.swipeUp() }
        help.tap()

        let close = app.navigationBars.buttons["helpDoneButton"]
        XCTAssertTrue(close.appears(within: 5))
        XCTAssertEqual(close.label, "Done")
        XCTAssertTrue(close.isHittable)
        for identifier in ["helpLink-support", "helpLink-privacy"] {
            let link = app.buttons[identifier]
            XCTAssertTrue(link.exists)
            XCTAssertGreaterThanOrEqual(link.frame.height, 44)
        }
        close.tap()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 5))
    }

    @MainActor
    func testHelpAndPrivacyBeforeAndAfterSignIn() {
        let app = launchApp()
        let help = app.buttons["helpAndPrivacyButton"]
        XCTAssertTrue(help.appears(within: 10))
        help.tap()
        XCTAssertTrue(app.buttons["helpLink-support"].appears(within: 5))
        XCTAssertTrue(app.buttons["helpLink-privacy"].exists)
        app.buttons["helpDoneButton"].tap()

        app.buttons["confirmDiscoveredServerButton"].tap()
        XCTAssertTrue(help.appears(within: 5))
        help.tap()
        XCTAssertTrue(app.buttons["helpLink-privacy"].appears(within: 5))
        app.buttons["helpDoneButton"].tap()
        app.buttons["moreSignInOptionsButton"].tap()
        app.buttons["quickConnectButton"].tap()
        openProfile(in: app)
        XCTAssertTrue(app.buttons["add-profile"].appears(within: 10))
        scrollTo(app.buttons["helpLink-support"], in: app)
        XCTAssertTrue(app.buttons["helpLink-privacy"].exists)
    }

    @MainActor
    func testFirstOpenShowsDeterministicDiscoveredServer() throws {
        let app = launchApp()

        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["Cinewisp"].exists)
        XCTAssertFalse(app.textFields["serverAddressField"].exists)
        XCTAssertTrue(app.buttons["rejectDiscoveredServerButton"].exists)
        XCTAssertFalse(app.buttons["cancelProfileSetupButton"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.buttons["showServerDetailsButton"].tap()
        XCTAssertTrue(app.alerts["Connection details"].staticTexts["http://jellyfin.test:8096"].exists)
    }

    @MainActor
    func testPreviouslyAttemptedDiscoveryStillFindsServer() {
        let app = launchApp(extraArguments: ["-easyfin.initialDiscoveryAttempted.v2", "YES"])
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        XCTAssertFalse(app.textFields["serverAddressField"].exists)
    }

    @MainActor
    func testCanEnterDetailsWhileDiscoveryContinues() {
        let app = launchApp(extraArguments: ["-ui-testing-slow-discovery"])
        let manual = app.buttons["manualDuringDiscoveryButton"]
        XCTAssertTrue(manual.appears(within: 5))
        manual.tap()
        XCTAssertTrue(app.textFields["serverAddressField"].appears(within: 5))
        let find = app.buttons["findServerButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 40), .completed)
        XCTAssertTrue(app.textFields["serverAddressField"].exists)
        XCTAssertFalse(app.buttons["confirmDiscoveredServerButton"].exists)
    }

    @MainActor
    func testLookingForALibrarySaysSo() {
        let app = launchApp(extraArguments: ["-ui-testing-endless-discovery"])
        let manual = app.buttons["manualDuringDiscoveryButton"]
        XCTAssertTrue(manual.appears(within: 5))
        manual.tap()
        let find = app.buttons["findServerButton"]
        XCTAssertTrue(find.appears(within: 5))
        XCTAssertEqual(find.label, "Looking…")
        XCTAssertFalse(find.isEnabled)
    }

    @MainActor
    func testDiscoveredServerIsRememberedAndRetriedAfterBeingUnavailable() {
        let app = launchApp()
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
        app.terminate()

        app.launchArguments = [
            "-ui-testing", "-ui-testing-keep-saved-choices", "-ui-testing-discovery-failure",
            "-ApplePersistenceIgnoreState", "YES"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
    }

    @MainActor
    func testManualAddressLoginCompletes() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.appears(within: 5))
        rejectButton.tap()
        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.appears(within: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.staticTexts["Sign in to Home Theater"].appears(within: 5))
        XCTAssertTrue(app.buttons["moreSignInOptionsButton"].exists)
        XCTAssertFalse(app.buttons["quickConnectButton"].exists)
        XCTAssertFalse(app.buttons["changeServerButton"].exists)
        XCTAssertTrue(app.navigationBars.buttons["Connect"].exists)
        app.buttons["moreSignInOptionsButton"].tap()
        XCTAssertTrue(app.buttons["quickConnectButton"].exists)
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.appears(within: 5))
        typeText("Viewer", into: username, app: app)
        let password = app.secureTextFields["passwordField"]
        typeText("test-password", into: password, app: app)
        app.buttons["signInButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Home"].appears(within: 5))
        XCTAssertTrue(app.tabBars.buttons["Browse"].exists)
        XCTAssertTrue(app.tabBars.buttons["My Lists"].exists)
        XCTAssertTrue(app.tabBars.buttons["Search"].exists)
        XCTAssertTrue(app.buttons["profileButton"].exists)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 5))
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].label.contains("12m left"))
        XCTAssertTrue(app.staticTexts["Next Up"].appears(within: 5))
        XCTAssertTrue(app.buttons["next-up-demo-episode"].exists)
        XCTAssertTrue(app.staticTexts["The Great Story · S2 E4 · 45m"].exists)
        XCTAssertTrue(app.buttons["home-library-demo-library"].exists)
        XCTAssertTrue(app.buttons["home-library-demo-show-library"].exists)
        XCTAssertTrue(app.buttons["see-all-recent-demo-library"].exists)
        XCTAssertTrue(app.buttons["see-all-recent-demo-show-library"].exists)
        XCTAssertTrue(app.staticTexts["Recommended for You"].exists)

        app.tabBars.buttons["My Lists"].tap()
        XCTAssertTrue(app.buttons["favorites-list"].appears(within: 5))
        XCTAssertTrue(app.buttons["collections-list"].exists)
        XCTAssertTrue(app.buttons["playlist-demo-playlist"].appears(within: 5))
        app.buttons["playlist-demo-playlist"].tap()
        XCTAssertTrue(app.buttons["play-all-playlist"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["The Great Adventure"].exists)
        XCTAssertTrue(app.staticTexts["A New Beginning"].exists)
        app.navigationBars.buttons["My Lists"].tap()

        app.buttons["new-playlist-button"].tap()
        let playlistName = app.alerts.textFields.firstMatch
        XCTAssertTrue(playlistName.appears(within: 5))
        typeText("Road Trip", into: playlistName, app: app)
        app.alerts.buttons["Create"].tapWhenStill()
        XCTAssertTrue(app.staticTexts["Road Trip"].appears(within: 5))
        app.tabBars.buttons["Home"].tap()

        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 5))
        XCTAssertTrue(app.buttons["trackMenuButton"].exists)
        XCTAssertTrue(app.otherElements["airPlayButton"].exists)
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Playback Speed"].appears(within: 5))
        XCTAssertTrue(app.buttons["Video Quality"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(app.buttons["skipSegmentButton"].appears(within: 5))
        closeVideo(in: app)

        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].appears(within: 10))
        app.buttons["browse-library-demo-library"].tap()
        XCTAssertTrue(app.buttons["filterMenuButton"].appears(within: 5))
        app.buttons["filterMenuButton"].tap()
        XCTAssertTrue(app.buttons["Favorites Only"].appears(within: 5))
        XCTAssertTrue(app.buttons["Collections Only"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).tap()
        XCTAssertTrue(app.staticTexts["The Great Adventure"].appears(within: 5))
        app.staticTexts["The Great Adventure"].tap()
        XCTAssertTrue(app.buttons["watchedActionButton"].appears(within: 5))
        XCTAssertTrue(app.buttons["Resume"].exists)
        XCTAssertTrue(app.buttons["startOverButton"].exists)
        XCTAssertTrue(app.staticTexts["People"].exists)
        XCTAssertTrue(app.staticTexts["You Might Also Like"].exists)
        XCTAssertTrue(app.buttons["favoriteActionButton"].exists)
        XCTAssertTrue(app.buttons["addToPlaylistButton"].exists)
        app.buttons["addToPlaylistButton"].tap()
        XCTAssertTrue(app.buttons["pick-playlist-demo-playlist"].appears(within: 5))
        app.buttons["pick-playlist-demo-playlist"].tap()
        // The list closes by itself after showing that it worked.
        XCTAssertTrue(app.buttons["pick-playlist-demo-playlist"].waitForNonExistence(timeout: 5))
        app.buttons["watchedActionButton"].tap()
        XCTAssertTrue(app.buttons["Mark Unwatched"].appears(within: 5))
        XCTAssertTrue(app.buttons["Remove Favorite"].exists)
        // A watched movie has nothing left to resume.
        XCTAssertTrue(app.buttons["Play"].exists)

        openProfile(in: app)
        XCTAssertTrue(app.buttons["profile-ui-test-user"].appears(within: 5))
        XCTAssertTrue(app.buttons["profile-ui-test-kids-user"].exists)
        XCTAssertTrue(app.buttons["add-profile"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.buttons["profile-ui-test-kids-user"].tap()
        openProfile(in: app)
        XCTAssertTrue(app.buttons["profile-ui-test-kids-user"].label.contains("Current"))
        app.buttons["add-profile"].tap()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 5))
    }

    @MainActor
    func testRejectedLoginShowsActionableError() throws {
        let app = launchApp(failingLogin: true)
        XCTAssertTrue(app.buttons["rejectDiscoveredServerButton"].appears(within: 5))
        app.buttons["rejectDiscoveredServerButton"].tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.appears(within: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.appears(within: 5))
        typeText("Viewer", into: username, app: app)
        // The keyboard's own button goes on to the password, and then signs in.
        username.typeText("\n")
        let password = app.secureTextFields["passwordField"]
        typeText("wrong-password", into: password, app: app)
        password.typeText("\n")

        XCTAssertTrue(app.staticTexts["We couldn't sign you in"].appears(within: 5))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Check your username'")
        ).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'sign in with a code'")
        ).firstMatch.exists)
    }

    @MainActor
    func testIncompleteServerSetupShowsActionableConnectionError() throws {
        let app = launchApp(extraArguments: ["-ui-testing-incomplete-setup"])
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.appears(within: 5))
        rejectButton.tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.appears(within: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.staticTexts["We couldn't connect"].appears(within: 5))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'finish its initial setup'")
        ).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["We couldn't read that"].exists)
    }

    @MainActor
    func testNativeBackNavigationReturnsToServerSetup() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.appears(within: 5))
        rejectButton.tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.appears(within: 5))
        XCTAssertTrue(app.buttons["findServerButton"].exists)
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()
        XCTAssertTrue(app.staticTexts["Sign in to Home Theater"].appears(within: 5))

        let backButton = app.navigationBars.buttons["Connect"]
        XCTAssertTrue(backButton.appears(within: 5))
        backButton.tap()

        XCTAssertTrue(app.textFields["serverAddressField"].appears(within: 5))
    }

    @MainActor
    func testSignInPointsToTheFieldThatIsMissing() {
        let app = launchApp()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        server.tap()
        let signIn = app.buttons["signInButton"]
        XCTAssertTrue(signIn.appears(within: 5))
        signIn.tap()
        let username = app.textFields["usernameField"]
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: username)
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
    }

    @MainActor
    func testSomeoneWithoutAPasswordCanSignIn() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        app.buttons["confirmDiscoveredServerButton"].tap()
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.appears(within: 5))
        typeText("Sam", into: username, app: app)
        app.buttons["signInButton"].tap()
        XCTAssertTrue(app.buttons["profileButton"].appears(within: 10))
    }

    @MainActor
    func testAPasswordIsAskedForWhenItIsNeeded() {
        let app = launchApp(failingLogin: true)
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        app.buttons["confirmDiscoveredServerButton"].tap()
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.appears(within: 5))
        typeText("Sam", into: username, app: app)
        app.buttons["signInButton"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'type the password'")).firstMatch.appears(within: 5))
    }
}
