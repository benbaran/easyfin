import XCTest

/// Finding and organizing titles.
final class LibraryUITests: TVTestCase {
    @MainActor
    func testVersionsAreOfferedOnTheTitlePage() throws {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["heroDetailsButton"])
        XCUIRemote.shared.press(.select)
        let version = app.buttons["versionButton"]
        XCTAssertTrue(version.appears(within: 10))
        // The page ignores presses until it has finished sliding in.
        assertFocused(app.buttons["playButton"])
        XCTAssertEqual(version.label, "Version, Automatic")
        try app.performAccessibilityAudit(for: .sufficientElementDescription)
        // The system doesn't tell tests when a menu's button is highlighted, but Version is last in its row.
        for _ in 0..<5 {
            XCUIRemote.shared.press(.right)
        }
        let page = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        page.lifetime = .keepAlways
        add(page)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Best Picture'")).firstMatch.appears(within: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testHoldingAPictureOpensItsMenuWithRemote() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let details = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Show Details'")).firstMatch
        XCTAssertTrue(details.appears(within: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // The menu begins with Resume, then Start from Beginning.
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.select)

        XCTAssertTrue(app.buttons["startOverButton"].appears(within: 10))
        assertFocused(app.buttons["playButton"])
        let actor = app.buttons["person-demo-person-1"]
        // The highlight moves to whichever card is closest, which can be the second one.
        let director = app.buttons["person-demo-person-2"]
        for _ in 0..<6 where !actor.hasFocus && !director.hasFocus {
            XCUIRemote.shared.press(.down)
            waitBriefly(for: director)
        }
        if director.hasFocus {
            XCUIRemote.shared.press(.left)
        }
        assertFocused(actor)
        XCUIRemote.shared.press(.select)
        let title = app.buttons["person-title-demo-movie"]
        XCTAssertTrue(title.appears(within: 10))
        assertFocused(title)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(actor.appears(within: 5))
        assertFocused(actor)
    }

    @MainActor
    func testRecentlyAddedShowOpensItsEpisodesWithRemote() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(show.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(show)
        XCUIRemote.shared.press(.select)

        // A show starts with its next episode, and its seasons follow.
        XCTAssertTrue(app.buttons["Play Season 2, Episode 4"].appears(within: 10))
        assertFocused(app.buttons["Play Season 2, Episode 4"])
        let season = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Season 2'")).firstMatch
        moveDownUntilFocused(season)
        XCUIRemote.shared.press(.select)
        let episode = app.buttons.matching(NSPredicate(format: "label CONTAINS 'A New Beginning'")).firstMatch
        XCTAssertTrue(episode.appears(within: 10))
        assertFocused(episode)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Play"].appears(within: 10))
        assertFocused(app.buttons["Play"])
        let watched = app.buttons["watchedActionButton"]
        XCTAssertTrue(app.buttons["addToPlaylistButton"].exists)
        XCUIRemote.shared.press(.right)
        assertFocused(watched)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Mark Unwatched"].appears(within: 5))
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["favoriteActionButton"])
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(episode.appears(within: 5))
        assertFocused(episode)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(season.appears(within: 5))
        assertFocused(season)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(show.appears(within: 5))
        assertFocused(show)
    }

    @MainActor
    func testBrowseAndReturnWithRemote() {
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        XCUIRemote.shared.press(.down)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: library
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 15), .completed)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["The Great Adventure"].appears(within: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(library.appears(within: 10))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: library
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 15), .completed)
    }

    @MainActor
    func testFilterButtonMakesRoomForCoversWhileScrolling() {
        let app = launchSignedInApp(extraArguments: ["-ui-testing-large-library"])
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        moveDownUntilFocused(library)
        XCUIRemote.shared.press(.select)

        let filters = app.buttons["filterMenuButton"]
        XCTAssertTrue(filters.appears(within: 10))
        // The first presses can arrive before the covers do.
        for _ in 0..<8 where filters.exists {
            XCUIRemote.shared.press(.down)
            _ = filters.waitForNonExistence(timeout: 1)
        }
        XCTAssertFalse(filters.exists)
        for _ in 0..<8 where !filters.exists {
            XCUIRemote.shared.press(.up)
            _ = filters.appears(within: 1)
        }
        XCTAssertTrue(filters.exists)
    }

    @MainActor
    func testFocusMovesAcrossPrimaryTabs() {
        let app = launchSignedInApp()
        focusHomeTab(in: app)

        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["Browse"])
        XCUIRemote.shared.press(.right)
        let myLists = app.buttons["My Lists"]
        assertFocused(myLists)
        let newPlaylist = app.cells.containing(.button, identifier: "new-playlist-button").firstMatch
        moveDownUntilFocused(newPlaylist)
        moveUpUntilFocused(myLists)

        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["Search"])
        XCUIRemote.shared.press(.right)
        let profile = app.buttons["Profile"]
        assertFocused(profile)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["add-profile"].appears(within: 5))
    }

    @MainActor
    func testPlaylistActionsWithRemote() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        let playlist = app.buttons["playlist-demo-playlist"]
        XCTAssertTrue(playlist.appears(within: 10))
        moveDownUntilFocused(app.cells.containing(.button, identifier: "playlist-demo-playlist").firstMatch)
        XCUIRemote.shared.press(.select)

        let play = app.buttons["Play The Great Adventure"]
        XCTAssertTrue(play.appears(within: 5))
        let menu = app.buttons["More options for The Great Adventure"]
        XCTAssertTrue(menu.exists)

        openMenu(app.buttons["playlist-actions"])
        let rename = app.descendants(matching: .any)["Rename"].firstMatch
        XCTAssertTrue(rename.appears(within: 5))
        attachPicture()
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(rename.waitForNonExistence(timeout: 15))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(playlist.appears(within: 5))
    }

    @MainActor
    func testSortAndFilterWithRemote() {
        continueAfterFailure = false
        // The choice is remembered, so this ignores one from an earlier run.
        let app = launchSignedInApp(extraArguments: ["-easyfin.libraryFilters.demo-library", "none"])
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        moveDownUntilFocused(library)
        XCUIRemote.shared.press(.select)

        let filters = app.buttons["filterMenuButton"]
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'The Great Adventure'")).firstMatch.appears(within: 10))
        XCTAssertEqual(filters.label, "Sort & Filter")
        openMenu(filters)
        XCTAssertTrue(app.descendants(matching: .any)["Favorites Only"].firstMatch.appears(within: 5))
        attachPicture()
        // Sort is the first choice, and has choices of its own.
        XCUIRemote.shared.press(.select)
        let newest = app.descendants(matching: .any)["Recently Added"].firstMatch
        XCTAssertTrue(newest.appears(within: 5))
        attachPicture()
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Filters On"].appears(within: 5))
        attachPicture()

        // Back to the usual order, also for the next test.
        openMenu(filters)
        XCTAssertTrue(app.descendants(matching: .any)["Favorites Only"].firstMatch.appears(within: 5))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(newest.appears(within: 5))
        for _ in 0..<3 {
            XCUIRemote.shared.press(.up)
        }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Sort & Filter"].appears(within: 5))
    }

    /// Goes up to the button beside a page's name and presses it. The highlight belongs to a part of the button.
    @MainActor
    private func openMenu(_ button: XCUIElement) {
        XCTAssertTrue(button.appears(within: 10))
        let highlight = button.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        // A menu that just closed takes a moment to give the highlight back, and going up from there leaves the page.
        for _ in 0..<4 where !highlight.appears(within: 2) {
            XCUIRemote.shared.press(.up)
        }
        XCTAssertTrue(highlight.appears(within: 2))
        XCUIRemote.shared.press(.select)
    }

    @MainActor
    private func attachPicture() {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// VoiceOver reads these names aloud, so a button without one is unusable.
    @MainActor
    func testMainScreensHaveSpokenNames() throws {
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        try app.performAccessibilityAudit(for: .sufficientElementDescription)
        focusHomeTab(in: app)
        for _ in 0..<4 {
            XCUIRemote.shared.press(.right)
            try app.performAccessibilityAudit(for: .sufficientElementDescription)
        }
    }

    @MainActor
    func testRecentSearchesComeBeforeTheClearButton() throws {
        let searches = ["http://jellyfin.test:8096|ui-test-user": ["The Great Adventure", "comedy"]]
        let saved = try JSONEncoder().encode(searches).map { String(format: "%02x", $0) }.joined()
        let app = launchSignedInApp(extraArguments: ["-easyfin.recentSearches", "<\(saved)>"])
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        for _ in 0..<3 { XCUIRemote.shared.press(.right) }
        assertFocused(app.buttons["Search"])
        let search = app.buttons["recent-search-The Great Adventure"]
        XCTAssertTrue(search.appears(within: 5))
        moveDownUntilFocused(search)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["search-result-demo-movie"].appears(within: 5))
    }
}
