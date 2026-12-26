import UIKit
import XCTest

final class LibraryUITests: UITestCase {
    @MainActor
    func testLargeLibraryLoadsMoreWhileScrolling() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-large-library"])
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.appears(within: 10))
        browse.tap()
        app.buttons["browse-library-demo-library"].tap()
        XCTAssertTrue(app.staticTexts["Movie 01"].appears(within: 5) || app.buttons["Movie 01, 2025, 18m"].exists)
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movie 30'")).firstMatch
        for _ in 0..<12 {
            if last.exists { break }
            app.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(last.appears(within: 5))

        last.tap()
        XCTAssertTrue(app.buttons["moreItemActionsButton"].appears(within: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(last.appears(within: 5), "Returning to a list should keep the viewer's place")
    }

    @MainActor
    func testSearchFindsResultsWhileTyping() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let search = app.tabBars.buttons["Search"]
        XCTAssertTrue(search.appears(within: 10))
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.appears(within: 5))
        typeText("great", into: field, app: app)
        XCTAssertTrue(app.staticTexts["Movies"].appears(within: 5))
        XCTAssertTrue(app.buttons["search-result-demo-movie"].exists)
        XCTAssertTrue(app.staticTexts["Shows"].exists)
        XCTAssertFalse(app.staticTexts["Music"].exists)

        field.typeText("est hits")
        XCTAssertTrue(app.staticTexts["No results"].appears(within: 5))
        XCTAssertFalse(app.buttons["search-result-demo-movie"].exists)

        app.buttons["Clear text"].firstMatch.tap()
        typeText("morning", into: field, app: app)
        let album = app.buttons["search-result-demo-album"]
        XCTAssertTrue(album.appears(within: 5))
        album.tap()
        XCTAssertTrue(app.buttons["music-song-demo-song-1"].appears(within: 5))
    }

    @MainActor
    func testMissingArtworkStopsLoading() {
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        let finished = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "count == 0"),
            object: app.activityIndicators
        )
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 15), .completed)
    }

    @MainActor
    func testPlaylistEditorCreatesRenamesAndCancels() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.appears(within: 10))
            sidebar.tap()
            app.cells["list.star"].tap()
        } else {
            app.tabBars.buttons["My Lists"].tap()
        }

        let create = app.buttons["new-playlist-button"]
        XCTAssertTrue(create.appears(within: 10))
        create.tap()
        let save = app.navigationBars.buttons["savePlaylistButton"]
        XCTAssertTrue(save.appears(within: 5))
        XCTAssertFalse(save.isEnabled)
        app.navigationBars.buttons["cancelPlaylistButton"].tap()
        XCTAssertTrue(create.appears(within: 5))

        create.tap()
        typeText("Weekend Movies", into: app.textFields["playlistNameField"], app: app)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let playlist = app.buttons["Weekend Movies"]
        XCTAssertTrue(playlist.appears(within: 5))
        playlist.tap()
        let actions = app.buttons["playlist-actions"]
        XCTAssertTrue(actions.appears(within: 5))
        XCTAssertTrue(actions.isHittable)
        actions.tap()
        app.buttons["Rename"].tap()
        XCTAssertTrue(app.textFields["playlistNameField"].appears(within: 5))
        typeText(" Together", into: app.textFields["playlistNameField"], app: app)
        app.navigationBars.buttons["cancelPlaylistButton"].tap()
        XCTAssertTrue(app.navigationBars["Weekend Movies"].appears(within: 5))

        app.buttons["playlist-actions"].tap()
        app.buttons["Rename"].tap()
        typeText(" Together", into: app.textFields["playlistNameField"], app: app)
        save.tap()
        XCTAssertTrue(app.navigationBars["Weekend Movies Together"].appears(within: 5))
    }

    @MainActor
    func testRecentlyAddedShowOpensItsEpisodes() {
        let app = launchApp(signedIn: true)

        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        scrollTo(show, in: app)
        show.tap()
        XCTAssertTrue(app.navigationBars["The Great Story"].appears(within: 5))
        let season = app.staticTexts["Season 2"]
        XCTAssertTrue(season.appears(within: 5))
        season.tap()
        XCTAssertTrue(app.navigationBars["Season 2"].appears(within: 5))
        let episode = app.staticTexts["A New Beginning"]
        XCTAssertTrue(episode.appears(within: 5))
        episode.tap()
        XCTAssertTrue(app.buttons["Play"].appears(within: 5))
        app.buttons["Play"].tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testHomeOpensALibraryAndEverythingNewInIt() {
        let app = launchApp(signedIn: true)
        let library = app.buttons["home-library-demo-show-library"]
        XCTAssertTrue(library.appears(within: 10))
        library.tap()
        XCTAssertTrue(app.navigationBars["Shows"].appears(within: 5))
        app.navigationBars.buttons["Home"].tap()

        let heading = app.buttons["see-all-recent-demo-show-library"]
        scrollTo(heading, in: app)
        // A new episode goes by its show's name, which is what people look for.
        XCTAssertTrue(app.buttons["The Great Story, S2 E5 · The Road Ahead"].exists)
        heading.tap()
        XCTAssertTrue(app.navigationBars["Recently Added in Shows"].appears(within: 5))
    }

    @MainActor
    func testIPadSidebarNavigation() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Sidebar navigation is available on iPad.")
        }
        let app = launchApp()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 5))
        server.tap()
        let options = app.buttons["moreSignInOptionsButton"]
        XCTAssertTrue(options.appears(within: 5))
        options.tap()
        app.buttons["quickConnectButton"].tap()
        let sidebarToggle = app.buttons["ToggleSideBar"]
        XCTAssertTrue(sidebarToggle.appears(within: 10))
        sidebarToggle.tap()
        app.cells["square.grid.2x2"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].appears(within: 5))
        app.buttons["browse-library-demo-library"].tap()
        XCTAssertTrue(app.staticTexts["The Great Adventure"].appears(within: 5))
        app.navigationBars.buttons["Browse"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].appears(within: 5))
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
    func testItemDetailsAtLargestTextSize() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])

        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.appears(within: 10))
            sidebar.tap()
            app.cells["square.grid.2x2"].tap()
        } else {
            let browse = app.tabBars.buttons["Browse"]
            XCTAssertTrue(browse.appears(within: 10))
            browse.tap()
        }
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        library.tap()
        let title = app.staticTexts["The Great Adventure"]
        XCTAssertTrue(title.appears(within: 10))
        title.tap()

        let more = app.buttons["moreItemActionsButton"]
        XCTAssertTrue(more.appears(within: 10))
        let year = app.staticTexts.matching(identifier: "2025").firstMatch
        XCTAssertTrue(year.exists)
        let font = UIFont.preferredFont(
            forTextStyle: .subheadline,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        )
        let yearWidth = ("2025" as NSString).size(withAttributes: [.font: font]).width
        XCTAssertGreaterThanOrEqual(year.frame.width, floor(yearWidth))
        for action in ["Resume", "startOverButton", "moreItemActionsButton"] {
            let button = app.buttons[action]
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        XCTAssertFalse(app.buttons["watchedActionButton"].exists)
        more.tap()
        let watched = app.buttons["watchedActionButton"]
        XCTAssertTrue(watched.appears(within: 5))
        for action in ["watchedActionButton", "favoriteActionButton", "addToPlaylistButton"] {
            let button = app.buttons[action]
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertEqual(button.frame.width, more.frame.width, accuracy: 1)
        }
        watched.tap()
        XCTAssertTrue(app.buttons["Mark Unwatched"].appears(within: 5))
        // A finished movie starts from the beginning anyway.
        XCTAssertTrue(app.buttons["Play"].exists)
        XCTAssertFalse(app.buttons["startOverButton"].exists)
    }

    @MainActor
    func testHoldingAPictureOffersWhatToDoWithIt() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.press(forDuration: 1.2)
        for action in ["Resume", "Start from Beginning", "Show Details", "Mark Watched", "Add to Playlist"] {
            XCTAssertTrue(app.buttons[action].appears(within: 5), "\(action) should be in the menu")
        }
        app.buttons["Add to Playlist"].tap()
        XCTAssertTrue(app.buttons["pick-playlist-demo-playlist"].appears(within: 5))
        app.buttons["cancelPlaylistPicker"].tap()

        XCTAssertTrue(movie.appears(within: 5))
        movie.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Remove from Continue Watching"].appears(within: 5))
        app.buttons["Remove from Continue Watching"].tap()
        let question = app.alerts["Remove from Continue Watching?"]
        XCTAssertTrue(question.appears(within: 5))
        question.buttons["Cancel"].tap()
        XCTAssertTrue(movie.exists)

        movie.press(forDuration: 1.2)
        app.buttons["Remove from Continue Watching"].tap()
        XCTAssertTrue(question.appears(within: 5))
        question.buttons["Remove"].tap()
        XCTAssertTrue(movie.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testStartingOverAndFindingMoreWithAnActor() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Show Details"].appears(within: 5))
        app.buttons["Show Details"].tap()

        let startOver = app.buttons["startOverButton"]
        XCTAssertTrue(startOver.appears(within: 5))
        startOver.tap()
        XCTAssertTrue(app.staticTexts["elapsedTime"].appears(within: 10))
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "0:00")
        app.buttons["Close player"].tap()

        let actor = app.buttons["person-demo-person-1"]
        XCTAssertTrue(startOver.appears(within: 5))
        scrollTo(actor, in: app)
        XCTAssertEqual(actor.label, "Avery Stone, Sam")
        actor.tap()
        XCTAssertTrue(app.navigationBars["Avery Stone"].appears(within: 5))
        XCTAssertTrue(app.buttons["person-title-demo-movie"].appears(within: 5))
        XCTAssertTrue(app.buttons["person-title-demo-series"].exists)
        app.buttons["person-title-demo-series"].tap()
        XCTAssertTrue(app.navigationBars["The Great Story"].appears(within: 5))
    }

    @MainActor
    private func verifyPlaylistAccessibility(largestText: Bool) {
        continueAfterFailure = false
        let arguments = largestText ? [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ] : []
        let app = launchApp(signedIn: true, extraArguments: arguments)

        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = app.buttons["ToggleSideBar"]
            XCTAssertTrue(sidebar.appears(within: 10))
            sidebar.tap()
            app.cells["list.star"].tap()
        } else {
            let myLists = app.tabBars.buttons["My Lists"]
            XCTAssertTrue(myLists.appears(within: 10))
            myLists.tap()
        }
        let playlist = app.buttons["playlist-demo-playlist"]
        if !playlist.exists {
            app.swipeUp()
        }
        XCTAssertTrue(playlist.appears(within: 5))
        playlist.tap()

        let play = app.buttons["Play The Great Adventure"]
        XCTAssertTrue(play.appears(within: 5))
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
        XCTAssertTrue(app.buttons["Remove from Playlist"].appears(within: 5))
    }

    @MainActor
    func testHomeExplainsLibraryFailureAndRecovers() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-libraries-failure"])

        XCTAssertTrue(app.staticTexts["Couldn't load your library"].appears(within: 10))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Wi-Fi'")
        ).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Loading your library…"].exists)

        app.buttons["Try Again"].tap()
        XCTAssertTrue(app.staticTexts["Continue Watching"].appears(within: 5))
        XCTAssertFalse(app.otherElements["home-notice"].exists)
    }

    @MainActor
    func testHomeExplainsEmptyLibrary() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-no-libraries"])

        XCTAssertTrue(app.staticTexts["Nothing to watch yet"].appears(within: 10))
        XCTAssertTrue(app.buttons["empty-library-retry"].exists)
        XCTAssertFalse(app.staticTexts["Loading your library…"].exists)
    }

    /// Small tap areas and unnamed buttons are easy to add by accident and hard to notice.
    @MainActor
    func testMainScreensAreEasyToTapAndNamed() throws {
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        try audit(app)
        app.buttons["Browse"].firstMatch.tap()
        XCTAssertTrue(app.buttons["browse-music"].appears(within: 5))
        try audit(app)
        app.buttons["My Lists"].firstMatch.tap()
        XCTAssertTrue(app.buttons["new-playlist-button"].appears(within: 5))
        try audit(app)
        app.buttons["Search"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Suggestions"].appears(within: 5))
        try audit(app)
        app.buttons["Home"].firstMatch.tap()
        openProfile(in: app)
        try audit(app)
    }

    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription])
    }

    @MainActor
    func testSearchSuggestsSomethingBeforeTyping() {
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        app.tabBars.buttons["Search"].tap()
        let suggestion = app.buttons["search-suggestion-demo-episode"]
        XCTAssertTrue(suggestion.appears(within: 5))
        suggestion.tap()
        XCTAssertTrue(app.buttons["moreItemActionsButton"].appears(within: 5))
    }

    @MainActor
    func testRecentSearchesCanBeRepeatedAndCleared() {
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.appears(within: 5))
        typeText("great adv", into: field, app: app)
        let result = app.buttons["search-result-demo-movie"]
        XCTAssertTrue(result.appears(within: 5))
        result.tap()
        XCTAssertTrue(app.buttons["moreItemActionsButton"].appears(within: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(result.appears(within: 5))
        field.tap()
        app.buttons["Clear text"].tap()

        let recent = app.buttons["recent-search-The Great Adventure"]
        XCTAssertTrue(recent.appears(within: 5))
        recent.tap()
        XCTAssertTrue(result.appears(within: 5))
        field.tap()
        app.buttons["Clear text"].tap()
        let clear = app.buttons["clearRecentSearchesButton"]
        XCTAssertTrue(clear.appears(within: 5))
        clear.tap()
        XCTAssertFalse(recent.exists)
    }

    /// Very large text once broke names into single letters.
    @MainActor
    func testProfileNamesStayWholeAtLargestTextSize() {
        let app = launchApp(signedIn: true, extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        openProfile(in: app)
        let current = app.staticTexts["Current"]
        XCTAssertTrue(current.appears(within: 5))
        XCTAssertGreaterThan(current.frame.width, current.frame.height)
    }
}
