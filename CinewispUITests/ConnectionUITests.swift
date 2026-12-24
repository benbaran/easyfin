import UIKit
import XCTest

final class ConnectionUITests: XCTestCase {
    @MainActor
    func testHelpUsesAccessibleToolbarAtLargestTextSize() {
        let app = launchApp(extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        let help = app.buttons["helpAndPrivacyButton"]
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        if !help.isHittable { app.swipeUp() }
        help.tap()

        let close = app.navigationBars.buttons["helpDoneButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertEqual(close.label, "Close Help & Privacy")
        XCTAssertTrue(close.isHittable)
        for identifier in ["helpLink-support", "helpLink-privacy"] {
            let link = app.buttons[identifier]
            XCTAssertTrue(link.exists)
            XCTAssertGreaterThanOrEqual(link.frame.height, 44)
        }
        close.tap()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPlaylistEditorCreatesRenamesAndCancels() {
        continueAfterFailure = false
        let app = launchApp()
        signInWithQuickConnect(app)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
            sidebar.tap()
            app.cells["list.star"].tap()
        } else {
            app.tabBars.buttons["My Lists"].tap()
        }

        let create = app.buttons["new-playlist-button"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
        let save = app.navigationBars.buttons["savePlaylistButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        app.navigationBars.buttons["cancelPlaylistButton"].tap()
        XCTAssertTrue(create.waitForExistence(timeout: 5))

        create.tap()
        typeText("Weekend Movies", into: app.textFields["playlistNameField"], app: app)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let playlist = app.buttons["Weekend Movies"]
        XCTAssertTrue(playlist.waitForExistence(timeout: 5))
        playlist.tap()
        let actions = app.buttons["playlist-actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        XCTAssertTrue(actions.isHittable)
        actions.tap()
        app.buttons["Rename"].tap()
        XCTAssertTrue(app.textFields["playlistNameField"].waitForExistence(timeout: 5))
        typeText(" Together", into: app.textFields["playlistNameField"], app: app)
        app.navigationBars.buttons["cancelPlaylistButton"].tap()
        XCTAssertTrue(app.navigationBars["Weekend Movies"].waitForExistence(timeout: 5))

        app.buttons["playlist-actions"].tap()
        app.buttons["Rename"].tap()
        typeText(" Together", into: app.textFields["playlistNameField"], app: app)
        save.tap()
        XCTAssertTrue(app.navigationBars["Weekend Movies Together"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testHelpAndPrivacyBeforeAndAfterSignIn() {
        let app = launchApp()
        let help = app.buttons["helpAndPrivacyButton"]
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        help.tap()
        XCTAssertTrue(app.buttons["helpLink-support"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["helpLink-privacy"].exists)
        app.buttons["helpDoneButton"].tap()

        app.buttons["confirmDiscoveredServerButton"].tap()
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        help.tap()
        XCTAssertTrue(app.buttons["helpLink-privacy"].waitForExistence(timeout: 5))
        app.buttons["helpDoneButton"].tap()
        app.buttons["moreSignInOptionsButton"].tap()
        app.buttons["quickConnectButton"].tap()
        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
            sidebar.tap()
            app.cells["person.crop.circle"].tap()
        } else {
            app.tabBars.buttons["Profile"].tap()
        }
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        if !help.isHittable { app.swipeUp() }
        help.tap()
        XCTAssertTrue(app.buttons["helpLink-support"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["helpLink-privacy"].exists)
        app.buttons["helpDoneButton"].tap()
    }

    @MainActor
    func testHelpDoesNotInterruptPendingSignIn() {
        let app = launchApp(extraArguments: ["-ui-testing-slow-profile-authentication"])
        signInWithQuickConnect(app)
        app.tabBars.buttons["Profile"].tap()
        let addProfile = app.buttons["add-profile"]
        XCTAssertTrue(addProfile.waitForExistence(timeout: 10))
        addProfile.tap()
        app.buttons["confirmDiscoveredServerButton"].tap()
        app.buttons["moreSignInOptionsButton"].tap()
        app.buttons["quickConnectButton"].tap()
        XCTAssertTrue(app.staticTexts["Enter this code on another device"].waitForExistence(timeout: 5))
        app.scrollViews.buttons["helpAndPrivacyButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["helpLink-support"].waitForExistence(timeout: 5))
        app.buttons["helpDoneButton"].tap()
        XCTAssertTrue(addProfile.waitForExistence(timeout: 15))
    }

    @MainActor
    func testFirstOpenShowsDeterministicDiscoveredServer() throws {
        let app = launchApp()

        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["serverAddressField"].exists)
    }

    @MainActor
    func testCanEnterDetailsWhileDiscoveryContinues() {
        let app = launchApp(extraArguments: ["-ui-testing-slow-discovery"])
        let manual = app.buttons["manualDuringDiscoveryButton"]
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()
        XCTAssertTrue(app.textFields["serverAddressField"].waitForExistence(timeout: 5))
        let find = app.buttons["findServerButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        XCTAssertTrue(app.textFields["serverAddressField"].exists)
        XCTAssertFalse(app.buttons["confirmDiscoveredServerButton"].exists)
    }

    @MainActor
    func testDiscoveredServerIsRememberedAndRetriedAfterBeingUnavailable() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 10))
        app.terminate()

        app.launchArguments = [
            "-ui-testing", "-ui-testing-keep-saved-servers", "-ui-testing-server-unavailable",
            "-ApplePersistenceIgnoreState", "YES"
        ]
        app.launch()
        let find = app.buttons["findServerButton"]
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["server-demo-server"].exists)
        XCTAssertFalse(app.buttons["confirmDiscoveredServerButton"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.terminate()

        app.launchArguments = [
            "-ui-testing", "-ui-testing-keep-saved-servers", "-ui-testing-no-local-discovery",
            "-ApplePersistenceIgnoreState", "YES"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testReachableSavedServerIsOfferedWhenDiscoveryFails() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 10))
        app.terminate()

        app.launchArguments = [
            "-ui-testing", "-ui-testing-keep-saved-servers", "-ui-testing-discovery-failure",
            "-ApplePersistenceIgnoreState", "YES"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testRejectingDiscoveredServerShowsAdvancedConnectionOptions() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()

        XCTAssertTrue(app.textFields["serverAddressField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["findServerButton"].exists)
    }

    @MainActor
    func testRecentlyAddedShowOpensItsEpisodes() {
        let app = launchApp()
        signInWithQuickConnect(app)

        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        show.tap()
        XCTAssertTrue(app.navigationBars["The Great Story"].waitForExistence(timeout: 5))
        let season = app.staticTexts["Season 2"]
        XCTAssertTrue(season.waitForExistence(timeout: 5))
        season.tap()
        XCTAssertTrue(app.navigationBars["Season 2"].waitForExistence(timeout: 5))
        let episode = app.staticTexts["A New Beginning"]
        XCTAssertTrue(episode.waitForExistence(timeout: 5))
        episode.tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        app.buttons["Play"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testRecentlyAddedMovieStillPlaysImmediately() {
        let app = launchApp()
        signInWithQuickConnect(app)

        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        show.swipeLeft()
        let movie = app.buttons["recently-added-demo-movie"]
        XCTAssertTrue(movie.waitForExistence(timeout: 5))
        movie.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testPlaybackArtworkSurvivesBackgrounding() {
        let app = launchApp()
        signInWithQuickConnect(app)
        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 10))

        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 10))
        app.buttons["Close player"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualAddressLoginCompletes() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()
        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.staticTexts["Sign in to Home Theater"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["moreSignInOptionsButton"].exists)
        XCTAssertFalse(app.buttons["quickConnectButton"].exists)
        XCTAssertFalse(app.buttons["changeServerButton"].exists)
        XCTAssertTrue(app.navigationBars.buttons["Connect"].exists)
        app.buttons["moreSignInOptionsButton"].tap()
        XCTAssertTrue(app.buttons["quickConnectButton"].exists)
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        typeText("Viewer", into: username, app: app)
        let password = app.secureTextFields["passwordField"]
        typeText("test-password", into: password, app: app)
        app.buttons["signInButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Browse"].exists)
        XCTAssertTrue(app.tabBars.buttons["My Lists"].exists)
        XCTAssertTrue(app.tabBars.buttons["Search"].exists)
        XCTAssertTrue(app.tabBars.buttons["Profile"].exists)
        XCTAssertTrue(app.staticTexts["Continue Watching"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].exists)
        XCTAssertTrue(app.staticTexts["12m left"].exists)
        XCTAssertTrue(app.staticTexts["Next Up"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["next-up-demo-episode"].exists)
        XCTAssertTrue(app.staticTexts["The Great Story · S2 E4"].exists)
        XCTAssertTrue(app.staticTexts["Recently Added"].exists)
        XCTAssertTrue(app.staticTexts["Recommended for You"].exists)
        XCTAssertTrue(app.buttons["see-all-recent"].exists)

        app.tabBars.buttons["My Lists"].tap()
        XCTAssertTrue(app.buttons["favorites-list"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["collections-list"].exists)
        XCTAssertTrue(app.buttons["playlist-demo-playlist"].waitForExistence(timeout: 5))
        app.buttons["playlist-demo-playlist"].tap()
        XCTAssertTrue(app.buttons["play-all-playlist"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The Great Adventure"].exists)
        XCTAssertTrue(app.staticTexts["A New Beginning"].exists)
        app.navigationBars.buttons["My Lists"].tap()

        app.buttons["new-playlist-button"].tap()
        let playlistName = app.textFields["playlistNameField"]
        XCTAssertTrue(playlistName.waitForExistence(timeout: 5))
        typeText("Road Trip", into: playlistName, app: app)
        app.buttons["savePlaylistButton"].tap()
        XCTAssertTrue(app.staticTexts["Road Trip"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()

        app.buttons["continue-watching-demo-movie"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["trackMenuButton"].exists)
        XCTAssertTrue(app.otherElements["airPlayButton"].exists)
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Playback Speed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Subtitles"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).tap()
        XCTAssertTrue(app.buttons["chaptersButton"].exists)
        XCTAssertTrue(app.buttons["skipSegmentButton"].exists)
        app.buttons["chaptersButton"].tap()
        XCTAssertTrue(app.staticTexts["Choose a moment"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The journey begins"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Close player"].tap()

        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].waitForExistence(timeout: 10))
        app.buttons["browse-library-demo-library"].tap()
        XCTAssertTrue(app.buttons["filterMenuButton"].waitForExistence(timeout: 5))
        app.buttons["filterMenuButton"].tap()
        XCTAssertTrue(app.buttons["Favorites Only"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Collections Only"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)).tap()
        XCTAssertTrue(app.staticTexts["The Great Adventure"].waitForExistence(timeout: 5))
        app.staticTexts["The Great Adventure"].tap()
        let more = app.buttons["moreItemActionsButton"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Resume"].exists)
        XCTAssertFalse(app.buttons["watchedActionButton"].exists)
        XCTAssertFalse(app.buttons["favoriteActionButton"].exists)
        XCTAssertFalse(app.buttons["addToPlaylistButton"].exists)
        more.tap()
        XCTAssertTrue(app.buttons["watchedActionButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["People"].exists)
        XCTAssertTrue(app.staticTexts["You might also like"].exists)
        XCTAssertTrue(app.buttons["favoriteActionButton"].exists)
        XCTAssertTrue(app.buttons["addToPlaylistButton"].exists)
        app.buttons["addToPlaylistButton"].tap()
        XCTAssertTrue(app.buttons["pick-playlist-demo-playlist"].waitForExistence(timeout: 5))
        app.buttons["pick-playlist-demo-playlist"].tap()
        app.buttons["watchedActionButton"].tap()
        XCTAssertTrue(app.buttons["Mark Unwatched"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Remove Favorite"].exists)
        more.tap()
        XCTAssertFalse(app.buttons["watchedActionButton"].exists)
        XCTAssertTrue(app.buttons["Resume"].exists)

        app.tabBars.buttons["Profile"].tap()
        XCTAssertTrue(app.buttons["profile-ui-test-user"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["profile-ui-test-kids-user"].exists)
        XCTAssertTrue(app.buttons["add-profile"].exists)
        XCTAssertFalse(app.staticTexts["http://jellyfin.test:8096"].exists)
        app.buttons["profile-ui-test-kids-user"].tap()
        XCTAssertFalse(app.buttons["profile-ui-test-kids-user"].isEnabled)
        app.buttons["add-profile"].tap()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRejectedLoginShowsActionableError() throws {
        let app = launchApp(failingLogin: true)
        XCTAssertTrue(app.buttons["rejectDiscoveredServerButton"].waitForExistence(timeout: 5))
        app.buttons["rejectDiscoveredServerButton"].tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        typeText("Viewer", into: username, app: app)
        let password = app.secureTextFields["passwordField"]
        typeText("wrong-password", into: password, app: app)
        app.buttons["signInButton"].tap()

        XCTAssertTrue(app.staticTexts["We couldn't sign you in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Check your username'")
        ).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Quick Connect'")
        ).firstMatch.exists)
    }

    @MainActor
    func testCancellingProfileSetupKeepsCurrentProfileDuringQuickConnect() {
        let app = launchApp(extraArguments: ["-ui-testing-slow-profile-authentication"])
        signInWithQuickConnect(app)
        app.tabBars.buttons["Profile"].tap()
        let current = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        current.tap()
        XCTAssertFalse(current.isEnabled)

        let addProfile = app.buttons["add-profile"]
        addProfile.tap()
        let cancel = app.buttons["cancelProfileSetupButton"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(addProfile.waitForExistence(timeout: 5))
        XCTAssertFalse(current.isEnabled)

        addProfile.tap()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        app.buttons["moreSignInOptionsButton"].tap()
        app.buttons["quickConnectButton"].tap()
        XCTAssertTrue(app.staticTexts["Enter this code on another device"].waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(addProfile.waitForExistence(timeout: 5))
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: current)
        changed.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed)
        XCTAssertFalse(current.isEnabled)
    }

    @MainActor
    func testCancellingProfileSetupStopsPendingPasswordSignIn() {
        let app = launchApp(extraArguments: ["-ui-testing-slow-profile-authentication"])
        signInWithQuickConnect(app)
        app.tabBars.buttons["Profile"].tap()
        let current = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        current.tap()
        XCTAssertFalse(current.isEnabled)

        app.buttons["add-profile"].tap()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        let username = app.textFields["usernameField"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        typeText("Another Viewer", into: username, app: app)
        typeText("test-password", into: app.secureTextFields["passwordField"], app: app)
        app.buttons["signInButton"].tap()
        app.buttons["cancelProfileSetupButton"].tap()
        XCTAssertTrue(app.buttons["add-profile"].waitForExistence(timeout: 5))
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: current)
        changed.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed)
        XCTAssertFalse(current.isEnabled)
    }

    @MainActor
    func testIncompleteServerSetupShowsActionableConnectionError() throws {
        let app = launchApp(extraArguments: ["-ui-testing-incomplete-setup"])
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()

        XCTAssertTrue(app.staticTexts["We couldn't connect"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'finish its initial setup'")
        ).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["We couldn't read that"].exists)
    }

    @MainActor
    func testNativeBackNavigationReturnsToServerSetup() throws {
        let app = launchApp()
        let rejectButton = app.buttons["rejectDiscoveredServerButton"]
        XCTAssertTrue(rejectButton.waitForExistence(timeout: 5))
        rejectButton.tap()

        let serverAddress = app.textFields["serverAddressField"]
        XCTAssertTrue(serverAddress.waitForExistence(timeout: 5))
        typeText("jellyfin.test", into: serverAddress, app: app)
        app.buttons["continueButton"].tap()
        XCTAssertTrue(app.staticTexts["Sign in to Home Theater"].waitForExistence(timeout: 5))

        let backButton = app.navigationBars.buttons["Connect"]
        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        backButton.tap()

        XCTAssertTrue(app.textFields["serverAddressField"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testIPadSidebarNavigation() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Sidebar navigation is available on iPad.")
        }
        let app = launchApp()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        let options = app.buttons["moreSignInOptionsButton"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["quickConnectButton"].tap()
        let sidebarToggle = app.buttons["ToggleSideBar"]
        XCTAssertTrue(sidebarToggle.waitForExistence(timeout: 10))
        sidebarToggle.tap()
        app.cells["square.grid.2x2"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].waitForExistence(timeout: 5))
        app.buttons["browse-library-demo-library"].tap()
        XCTAssertTrue(app.staticTexts["The Great Adventure"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Browse"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testIPadProfileSwitch() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("This test verifies iPad profile switching.")
        }
        let app = launchApp()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        let options = app.buttons["moreSignInOptionsButton"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["quickConnectButton"].tap()
        let profileTab = app.buttons.matching(NSPredicate(format: "label == 'Profile'")).firstMatch
        XCTAssertTrue(profileTab.waitForExistence(timeout: 10))
        profileTab.tap()
        let kidsProfile = app.buttons["profile-ui-test-kids-user"]
        XCTAssertTrue(kidsProfile.waitForExistence(timeout: 5))
        kidsProfile.tap()
        XCTAssertTrue(kidsProfile.staticTexts["Current"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMusicBrowsingAndQueue() {
        verifyMusicBrowsingAndQueue(largestText: false)
    }

    @MainActor
    func testMusicControlsFitAtLargestTextSize() {
        verifyMusicBrowsingAndQueue(largestText: true)
    }

    @MainActor
    private func verifyMusicBrowsingAndQueue(largestText: Bool) {
        continueAfterFailure = false
        let app = launchApp(extraArguments: largestText ? [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ] : [])
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        let options = app.buttons["moreSignInOptionsButton"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["quickConnectButton"].tap()
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.waitForExistence(timeout: 10))
        browse.tap()
        app.buttons["browse-music"].tap()
        app.buttons["music-artists"].tap()
        let artist = app.buttons["music-artist-demo-artist"]
        XCTAssertTrue(artist.waitForExistence(timeout: 5))
        artist.tap()
        app.buttons["music-album-demo-album"].tap()
        let song = app.buttons["music-song-demo-song-1"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        let playing = app.staticTexts["music-now-playing"]
        XCTAssertTrue(playing.waitForExistence(timeout: 5))
        XCTAssertEqual(playing.label, "First Light")
        XCTAssertTrue(app.buttons["music-queue-1"].exists)
        let toggle = app.buttons["music-play-pause"]
        for _ in 0..<5 {
            if toggle.isHittable { break }
            app.swipeUp()
        }
        assertControlsFit([
            app.buttons["music-previous"], toggle, app.buttons["music-next"]
        ], in: app)
        XCTAssertFalse(app.buttons["music-previous"].isEnabled)
        app.buttons["music-play-pause"].tap()
        XCTAssertTrue(app.buttons["music-play-pause"].label.contains("Play"))
        app.buttons["music-play-pause"].tap()
        app.buttons["music-next"].tap()
        XCTAssertEqual(playing.label, "Open Sky")
        XCTAssertFalse(app.buttons["music-next"].isEnabled)
        app.buttons["music-previous"].tap()
        XCTAssertEqual(playing.label, "First Light")
        app.buttons["music-queue-1"].tap()
        XCTAssertEqual(playing.label, "Open Sky")
        app.buttons["Close player"].tap()
        XCTAssertTrue(song.waitForExistence(timeout: 5))

        app.tabBars.buttons["Home"].tap()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        movie.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["This video couldn't start"].exists)
    }

    @MainActor
    func testPlaylistActionsAreAccessibleAtLargestTextSize() {
        verifyPlaylistAccessibility(largestText: true)
    }

    @MainActor
    func testPlaylistActionsHaveAccessibleTouchTargets() {
        verifyPlaylistAccessibility(largestText: false)
    }

    @MainActor
    func testPlayerControlsFitAtLargestTextSize() {
        continueAfterFailure = false
        let app = launchApp(extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        signInWithQuickConnect(app)
        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        resume.tap()
        XCTAssertTrue(app.buttons["trackMenuButton"].waitForExistence(timeout: 10))
        assertPlayerControlsFit(in: app)

        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.width > app.frame.height },
            object: app
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        assertPlayerControlsFit(in: app)
        app.buttons["trackMenuButton"].tap()
        XCTAssertTrue(app.buttons["Playback Speed"].waitForExistence(timeout: 5))
        app.buttons["Playback Speed"].tap()
        let speed = app.buttons["1.5\u{00D7}"]
        for _ in 0..<3 {
            if speed.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(speed.isHittable)
        speed.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        app.buttons["Close player"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTimelineProvidesAccessibleSeekControl() {
        continueAfterFailure = false
        let app = launchApp()
        signInWithQuickConnect(app)

        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        resume.tap()
        let chapters = app.buttons["chaptersButton"]
        XCTAssertTrue(chapters.waitForExistence(timeout: 10))
        assertPlayerControlsFit(in: app)
        chapters.tap()

        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.label, "Playback position")
        let initialValue = slider.value as? String
        slider.adjust(toNormalizedSliderPosition: 0.5)
        XCTAssertNotEqual(slider.value as? String, initialValue)
        XCTAssertFalse(app.buttons["Close player"].exists)
        XCTAssertFalse(app.buttons["chaptersButton"].exists)
        XCTAssertFalse(app.buttons["trackMenuButton"].exists)
        app.buttons["timelineDoneButton"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        XCTAssertTrue(chapters.exists)
    }

    @MainActor
    private func assertPlayerControlsFit(in app: XCUIApplication) {
        assertControlsFit([
            app.buttons["Close player"],
            app.otherElements["airPlayButton"],
            app.buttons["chaptersButton"],
            app.buttons["trackMenuButton"]
        ], in: app)
    }

    @MainActor
    private func assertControlsFit(_ controls: [XCUIElement], in app: XCUIApplication) {
        for (index, control) in controls.enumerated() {
            XCTAssertTrue(control.exists)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            XCTAssertTrue(app.frame.contains(control.frame), "\(control.identifier) is outside the screen")
            if control.isEnabled {
                XCTAssertTrue(control.isHittable)
            }
            for other in controls.dropFirst(index + 1) {
                XCTAssertFalse(control.frame.intersects(other.frame), "Player controls overlap")
            }
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testItemDetailsAtLargestTextSize() {
        continueAfterFailure = false
        let app = launchApp(extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        signInWithQuickConnect(app)

        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
            sidebar.tap()
            app.cells["square.grid.2x2"].tap()
        } else {
            let browse = app.tabBars.buttons["Browse"]
            XCTAssertTrue(browse.waitForExistence(timeout: 10))
            browse.tap()
        }
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let title = app.staticTexts["The Great Adventure"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()

        let more = app.buttons["moreItemActionsButton"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        let year = app.staticTexts.matching(identifier: "2025").firstMatch
        XCTAssertTrue(year.exists)
        let font = UIFont.preferredFont(
            forTextStyle: .body,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        )
        let yearWidth = ("2025" as NSString).size(withAttributes: [.font: font]).width
        XCTAssertGreaterThanOrEqual(year.frame.width, floor(yearWidth))
        for action in ["Resume", "moreItemActionsButton"] {
            let button = app.buttons[action]
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        XCTAssertFalse(app.buttons["watchedActionButton"].exists)
        more.tap()
        let watched = app.buttons["watchedActionButton"]
        XCTAssertTrue(watched.waitForExistence(timeout: 5))
        for action in ["watchedActionButton", "favoriteActionButton", "addToPlaylistButton"] {
            let button = app.buttons[action]
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertEqual(button.frame.width, more.frame.width, accuracy: 1)
        }
        watched.tap()
        XCTAssertTrue(app.buttons["Mark Unwatched"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func verifyPlaylistAccessibility(largestText: Bool) {
        continueAfterFailure = false
        let arguments = largestText ? [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ] : []
        let app = launchApp(extraArguments: arguments)
        signInWithQuickConnect(app)

        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
            sidebar.tap()
            app.cells["list.star"].tap()
        } else {
            let myLists = app.tabBars.buttons["My Lists"]
            XCTAssertTrue(myLists.waitForExistence(timeout: 10))
            myLists.tap()
        }
        let playlist = app.buttons["playlist-demo-playlist"]
        if !playlist.exists {
            app.swipeUp()
        }
        XCTAssertTrue(playlist.waitForExistence(timeout: 5))
        playlist.tap()

        let play = app.buttons["Play The Great Adventure"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(play.frame.width, 44)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)

        if largestText {
            XCTAssertGreaterThan(play.frame.height, 50)
            let itemLink = app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH 'The Great Adventure'")
            ).firstMatch
            XCTAssertGreaterThan(itemLink.frame.width, 200)
        }
        let itemMenu = app.buttons["More options for The Great Adventure"]
        XCTAssertTrue(itemMenu.exists)
        XCTAssertGreaterThanOrEqual(itemMenu.frame.width, 44)
        XCTAssertGreaterThanOrEqual(itemMenu.frame.height, 44)
        XCTAssertEqual(app.buttons["playlist-actions"].label, "Playlist options")
        itemMenu.tap()
        XCTAssertTrue(app.buttons["Remove from Playlist"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testHomeExplainsLibraryFailureAndRecovers() {
        let app = launchApp(extraArguments: ["-ui-testing-libraries-failure"])
        signInWithQuickConnect(app)

        XCTAssertTrue(app.staticTexts["Library unavailable"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Wi-Fi'")
        ).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Loading libraries..."].exists)

        app.buttons["Try Again"].tap()
        XCTAssertTrue(app.staticTexts["Continue Watching"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["home-notice"].exists)
    }

    @MainActor
    func testHomeExplainsEmptyLibrary() {
        let app = launchApp(extraArguments: ["-ui-testing-no-libraries"])
        signInWithQuickConnect(app)

        XCTAssertTrue(app.staticTexts["Nothing to watch yet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["empty-library-retry"].exists)
        XCTAssertFalse(app.staticTexts["Loading libraries..."].exists)
    }

    @MainActor
    func testRejectedSavedSignInReturnsToSignInWithExplanation() {
        let app = launchApp(extraArguments: ["-ui-testing-session-expired"])
        signInWithQuickConnect(app)

        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'signed out'")
        ).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Please sign in again"].exists)
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)

        signInWithQuickConnect(app)
        XCTAssertTrue(app.staticTexts["Continue Watching"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testSigningOutReturnsToWorkingSignIn() {
        let app = launchApp()
        signInWithQuickConnect(app)
        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 10))
        profileTab.tap()
        app.buttons["Sign Out of All Profiles"].tap()
        app.buttons["Sign Out of All"].firstMatch.tap()
        signInWithQuickConnect(app)
        XCTAssertTrue(app.staticTexts["Continue Watching"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func signInWithQuickConnect(_ app: XCUIApplication) {
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        let options = app.buttons["moreSignInOptionsButton"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["quickConnectButton"].tap()
    }

    @MainActor
    private func launchApp(
        failingLogin: Bool = false,
        extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = [
            "-ui-testing",
            "-ApplePersistenceIgnoreState",
            "YES"
        ]
        if failingLogin {
            arguments.append("-ui-testing-login-failure")
        }
        arguments += extraArguments
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private func typeText(
        _ text: String,
        into element: XCUIElement,
        app: XCUIApplication
    ) {
        element.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) {
            element.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2))
        }
        element.typeText(text)
    }
}
