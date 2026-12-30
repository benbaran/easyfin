import XCTest

/// The Mac app's own windows, sidebar, menus and keys. What it shares with iPhone is tested there.
@MainActor
final class MacUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testTheSidebarOpensEveryPage() {
        let app = launchApp()
        for page in ["Favorites", "Collections", "Downloads", "Movies", "Shows", "Music", "Family Night", "Home"] {
            app.descendants(matching: .any)["sidebar-\(page)"].firstMatch.click()
            XCTAssertTrue(app.windows[page].waitForExistence(timeout: 10), "\(page) didn't open")
        }
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Favorites"].click()
        XCTAssertTrue(app.windows["Favorites"].waitForExistence(timeout: 10))
    }

    func testAVideoPlaysInItsOwnWindow() {
        let app = launchApp()
        app.descendants(matching: .any)["continue-watching-demo-movie"].firstMatch.click()
        let player = app.windows["The Great Adventure"]
        XCTAssertTrue(player.waitForExistence(timeout: 10))

        // Sample videos start paused. Space does the same as the menu's first command, which follows along.
        XCTAssertTrue(playbackCommand("Play", in: app))
        app.typeKey(" ", modifierFlags: [])
        XCTAssertTrue(playbackCommand("Pause", in: app))

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(player.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.windows["Home"].exists)
    }

    func testMusicPlaysBelowThePages() {
        let app = launchApp()
        app.descendants(matching: .any)["sidebar-Music"].firstMatch.click()
        app.descendants(matching: .any)["music-home-demo-album"].firstMatch.click()
        app.buttons["music-play-all"].firstMatch.click()
        let bar = app.descendants(matching: .any)["mini-player"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))

        app.descendants(matching: .any)["sidebar-Movies"].firstMatch.click()
        XCTAssertTrue(app.windows["Movies"].waitForExistence(timeout: 10))
        XCTAssertTrue(bar.exists)
        XCTAssertTrue(playbackCommand("Pause", in: app))
        app.descendants(matching: .any)["mini-player-stop"].firstMatch.click()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 10))
    }

    func testFindSearchesTheWholeLibrary() {
        let app = launchApp()
        app.typeKey("f", modifierFlags: .command)
        app.typeText("adventure")
        XCTAssertTrue(app.descendants(matching: .any)["search-result-demo-movie"].firstMatch.waitForExistence(timeout: 10))
    }

    func testPageKeysMoveThePage() {
        let app = launchApp(arguments: ["-ui-testing-large-library"])
        app.descendants(matching: .any)["sidebar-Movies"].firstMatch.click()
        let first = app.buttons["Movie 01, 2025, 18m"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.isHittable)

        app.typeKey(.pageDown, modifierFlags: [])
        XCTAssertTrue(wait(until: { !first.exists || !first.isHittable }))
        app.typeKey(.home, modifierFlags: [])
        XCTAssertTrue(wait(until: { first.exists && first.isHittable }))
    }

    func testSettingsHaveTheirOwnWindow() {
        let app = launchApp()
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.windows["Watching"].waitForExistence(timeout: 10))
        app.windows["Watching"].toolbars.buttons["Profiles"].click()
        XCTAssertTrue(app.windows["Profiles"].waitForExistence(timeout: 10))
    }

    func testSigningInOpensTheLibrary() {
        let app = launchApp(signedIn: false)
        app.buttons["confirmDiscoveredServerButton"].firstMatch.click()
        app.buttons["moreSignInOptionsButton"].firstMatch.click()
        app.buttons["quickConnectButton"].firstMatch.click()
        XCTAssertTrue(app.windows["Home"].waitForExistence(timeout: 20))
    }

    private func launchApp(signedIn: Bool = true, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The setting comes first. After another option, macOS takes "YES" for a file to open, and shows no window.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-ui-testing"] + (signedIn ? ["-ui-testing-signed-in"] : []) + arguments
        app.launch()
        if signedIn {
            XCTAssertTrue(app.windows["Home"].waitForExistence(timeout: 20))
        }
        return app
    }

    private func wait(until isTrue: () -> Bool) -> Bool {
        for _ in 0..<20 {
            if isTrue() { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.25))
        }
        return false
    }

    /// Opens the Playback menu to see whether a command is there and can be chosen, and closes it again.
    private func playbackCommand(_ title: String, in app: XCUIApplication) -> Bool {
        let menu = app.menuBars.menuBarItems["Playback"]
        for _ in 0..<5 {
            menu.click()
            let item = menu.menuItems[title].firstMatch
            let isReady = item.waitForExistence(timeout: 2) && item.isEnabled
            app.typeKey(.escape, modifierFlags: [])
            if isReady { return true }
        }
        return false
    }
}
