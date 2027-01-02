import XCTest

/// The Mac app's own windows, sidebar, menus and keys. What it shares with iPhone is tested there.
@MainActor
final class MacUITests: MacTestCase {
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
        // Everything in the player's own menus is in the menu bar too.
        for menu in ["Speed", "Video Quality", "Sleep Timer"] {
            XCTAssertTrue(playbackCommand(menu, in: app), "\(menu) is missing")
        }

        // By now the controls have left, and the window's own buttons with them.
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

        // Space pauses here too, but not while someone types.
        app.typeKey(" ", modifierFlags: [])
        XCTAssertTrue(playbackCommand("Play", in: app))
        app.typeKey("f", modifierFlags: .command)
        app.typeText("great adventure")
        XCTAssertTrue(app.descendants(matching: .any)["search-result-demo-movie"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(playbackCommand("Play", in: app))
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
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movie 01,'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.isHittable)

        app.typeKey(.pageDown, modifierFlags: [])
        XCTAssertTrue(wait(until: { !first.exists || !first.isHittable }))
        app.typeKey(.home, modifierFlags: [])
        XCTAssertTrue(wait(until: { first.exists && first.isHittable }))
    }

    func testGoingBackKeepsThePlaceOnThePage() {
        let app = launchApp(arguments: ["-ui-testing-large-library"])
        app.descendants(matching: .any)["sidebar-Movies"].firstMatch.click()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movie 01,'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        app.typeKey(.pageDown, modifierFlags: [])
        XCTAssertTrue(wait(until: { !first.exists || !first.isHittable }))

        let movies = app.windows["Movies"].buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movie '"))
        guard let movie = movies.allElementsBoundByIndex.first(where: \.isHittable) else { return XCTFail("No movie on the page") }
        let name = movie.label
        movie.click()
        XCTAssertTrue(app.windows["Movies"].waitForNonExistence(timeout: 10))
        app.toolbars.buttons["Back"].firstMatch.click()
        XCTAssertTrue(app.windows["Movies"].waitForExistence(timeout: 10))
        XCTAssertTrue(wait(until: { app.buttons[name].firstMatch.isHittable }))
        XCTAssertFalse(first.exists && first.isHittable)

        // The same with the keyboard, and refreshing keeps the place too.
        app.buttons[name].firstMatch.click()
        XCTAssertTrue(app.windows["Movies"].waitForNonExistence(timeout: 10))
        app.typeKey("[", modifierFlags: .command)
        XCTAssertTrue(app.windows["Movies"].waitForExistence(timeout: 10))
        app.typeKey("r", modifierFlags: .command)
        XCTAssertTrue(wait(until: { app.buttons[name].firstMatch.isHittable }))
        XCTAssertFalse(first.exists && first.isHittable)
    }

    func testThePlayerOpensAsLargeAsItWasLeft() {
        let app = launchApp()
        let player = app.windows["The Great Adventure"]
        openPlayer(in: app)
        let before = player.frame.width
        let corner = player.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -1, dy: -1))
        corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: -160, dy: -90)))
        XCTAssertTrue(wait(until: { player.frame.width < before - 80 }))
        let after = player.frame.width
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(player.waitForNonExistence(timeout: 10))

        openPlayer(in: app)
        XCTAssertEqual(player.frame.width, after, accuracy: 2)
    }

    func testTheAppQuitsWhileAVideoPlays() {
        let app = launchApp()
        openPlayer(in: app)
        app.typeKey(" ", modifierFlags: [])
        XCTAssertTrue(playbackCommand("Pause", in: app))
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }

    func testEverythingHasANameForVoiceOver() throws {
        let app = launchApp()
        var problems: [String] = []
        for page in ["Home", "Movies", "Music", "Family Night", "Downloads"] {
            app.descendants(matching: .any)["sidebar-\(page)"].firstMatch.click()
            XCTAssertTrue(app.windows[page].waitForExistence(timeout: 10))
            problems += try problemsForVoiceOver(on: page, in: app)
        }
        app.descendants(matching: .any)["sidebar-Home"].firstMatch.click()
        openPlayer(in: app)
        problems += try problemsForVoiceOver(on: "Player", in: app)
        app.typeKey("w", modifierFlags: .command)
        openWatchingSettings(in: app)
        problems += try problemsForVoiceOver(on: "Settings", in: app)
        XCTAssertEqual(problems, [])
    }

    func testSettingsHaveTheirOwnWindow() {
        let app = launchApp()
        openWatchingSettings(in: app)
        app.windows["Watching"].toolbars.buttons["Profiles"].click()
        XCTAssertTrue(app.windows["Profiles"].waitForExistence(timeout: 10))
    }

    func testInvitingSomeoneFromTheMenu() {
        let app = launchApp()
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Invite Someone…"].click()
        let name = app.textFields["inviteNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.click()
        name.typeText("Sam")
        photographForReview("invite", in: app)
        app.buttons["createInvitationButton"].click()
        XCTAssertTrue(app.descendants(matching: .any)["sendInvitationButton"].firstMatch.waitForExistence(timeout: 10))
        photographForReview("invite-ready", in: app)
        app.sheets.buttons["Done"].click()
        XCTAssertTrue(name.waitForNonExistence(timeout: 10))
    }

    func testOpeningAnInvitationAsksForAPassword() throws {
        // Here, a link starts another copy of an app that's still open, and the next test would find both.
        let app = launchApp()
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        let details = #"{"a":["https://watch.example"],"i":"server","l":"Home Library","p":"temporary","u":"Sam"}"#
        let code = Data(details.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        app.open(try XCTUnwrap(URL(string: "easyfin://invite?code=\(code)")))
        let password = app.secureTextFields["newPasswordField"]
        XCTAssertTrue(password.waitForExistence(timeout: 20))
        XCTAssertEqual(NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.benbaran.easyfin").count, 1)
        photographForReview("accept-invitation", in: app)
        app.sheets.buttons["Cancel"].click()
        XCTAssertTrue(password.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.windows["Home"].exists)
    }

    /// Kept with the results, to see how a sheet looks on a real Mac.
    private func photographForReview(_ name: String, in app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testSigningInOpensTheLibrary() {
        let app = launchApp(signedIn: false)
        app.buttons["confirmDiscoveredServerButton"].firstMatch.click()
        app.buttons["moreSignInOptionsButton"].firstMatch.click()
        app.buttons["quickConnectButton"].firstMatch.click()
        XCTAssertTrue(app.windows["Home"].waitForExistence(timeout: 20))
    }

    /// Everything someone can use without a name. The system's containers and window parts have none either, and
    /// VoiceOver passes over those.
    private func problemsForVoiceOver(on page: String, in app: XCUIApplication) throws -> [String] {
        let containers: [XCUIElement.ElementType] = [.other, .group, .touchBar, .valueIndicator]
        var problems: [String] = []
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion]) { issue in
            guard let element = issue.element else { return true }
            let isUnnamed = element.label.isEmpty && !containers.contains(element.elementType)
            if isUnnamed || issue.auditType == .hitRegion {
                problems.append("\(page): \(issue.compactDescription): \(element.identifier) \(element.label) \(element.frame)")
            }
            return true
        }
        return problems
    }

    private func openPlayer(in app: XCUIApplication) {
        app.descendants(matching: .any)["continue-watching-demo-movie"].firstMatch.click()
        XCTAssertTrue(app.windows["The Great Adventure"].waitForExistence(timeout: 10))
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
            // An open menu keeps the next key for itself, and closing can take a moment.
            _ = wait(until: { !item.isHittable })
            if isReady { return true }
        }
        return false
    }
}
