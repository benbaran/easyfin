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
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movie 01,'")).firstMatch.appears(within: 5))
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movie 30'")).firstMatch
        for _ in 0..<12 {
            if last.exists { break }
            app.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(last.appears(within: 5))

        last.tap()
        XCTAssertTrue(app.buttons["watchedActionButton"].appears(within: 5))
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
        let save = app.alerts.buttons["Create"]
        XCTAssertTrue(save.appears(within: 5))
        XCTAssertFalse(save.isEnabled)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(create.appears(within: 5))

        create.tap()
        typeText("Weekend Movies", into: app.alerts.textFields.firstMatch, app: app)
        XCTAssertTrue(save.isEnabled)
        save.tapWhenStill()
        let playlist = app.buttons["Weekend Movies"]
        XCTAssertTrue(playlist.appears(within: 5))
        playlist.tap()
        let actions = app.buttons["playlist-actions"]
        XCTAssertTrue(actions.appears(within: 5))
        XCTAssertTrue(actions.isHittable)
        actions.tap()
        app.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.appears(within: 5))
        typeText(" Together", into: app.alerts.textFields.firstMatch, app: app)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Weekend Movies"].appears(within: 5))

        app.buttons["playlist-actions"].tap()
        app.buttons["Rename"].tap()
        typeText(" Together", into: app.alerts.textFields.firstMatch, app: app)
        app.alerts.buttons["Save"].tapWhenStill()
        XCTAssertTrue(app.navigationBars["Weekend Movies Together"].appears(within: 5))
    }

    @MainActor
    func testATitlesNameMovesToTheTopWhileScrolling() {
        let app = launchApp(signedIn: true)
        app.tabBars.buttons["Browse"].tap()
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 5))
        library.tap()
        let movie = app.staticTexts["The Great Adventure"].firstMatch
        XCTAssertTrue(movie.appears(within: 5))
        movie.tap()
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
        let name = app.staticTexts["name-at-top"]
        XCTAssertFalse(name.exists, "The picture already shows the name")
        app.swipeUp()
        XCTAssertTrue(name.appears(within: 5))
    }

    @MainActor
    func testRecentlyAddedShowOpensItsEpisodes() {
        let app = launchApp(signedIn: true)

        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        scrollTo(show, in: app)
        show.tap()
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
        let season = app.staticTexts["Season 2"]
        scrollTo(season, in: app)
        XCTAssertTrue(app.buttons["4. A New Beginning, 45 minutes"].exists, "The episodes are on the show's own page")
        season.tap()
        XCTAssertTrue(app.navigationBars["Season 2"].appears(within: 5))
        let episode = app.buttons["4. A New Beginning, 45 minutes"]
        XCTAssertTrue(episode.appears(within: 5))
        XCTAssertFalse(app.buttons["filterMenuButton"].exists, "A season is already short and in order")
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
        XCTAssertTrue(app.buttons["The Great Story, Season 2, Episode 5, The Road Ahead"].exists)
        heading.tap()
        XCTAssertTrue(app.navigationBars["Recently Added in Shows"].appears(within: 5))
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'The Great Story'")).firstMatch
        XCTAssertTrue(show.appears(within: 5))
        show.tap()
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5), "Titles on the page open too")
    }

    @MainActor
    func testTrailersAndExtrasPlayFromTheTitlePage() {
        let app = launchApp(signedIn: true)
        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].appears(within: 10))
        app.buttons["browse-library-demo-library"].tap()
        let movie = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'The Great Adventure'")).firstMatch
        XCTAssertTrue(movie.appears(within: 5))
        movie.tap()

        let extra = app.buttons["extra-demo-extra-making"]
        scrollTo(extra, in: app)
        XCTAssertEqual(extra.label, "Finding the Way Home, Behind the Scenes, 3 minutes")
        extra.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testFiltersAreEasyToClear() {
        let app = launchApp(signedIn: true)
        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(app.buttons["browse-library-demo-library"].appears(within: 10))
        app.buttons["browse-library-demo-library"].tap()

        let filters = app.buttons.matching(identifier: "filterMenuButton")
        XCTAssertTrue(filters.firstMatch.appears(within: 5))
        // The bar's buttons come and go for a moment while the page slides in.
        let single = expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: filters)
        wait(for: [single], timeout: 15)
        XCTAssertEqual(filters.firstMatch.label, "Sort & Filter")
        filters.firstMatch.tap()
        XCTAssertTrue(app.buttons["Favorites Only"].appears(within: 5))
        XCTAssertFalse(app.buttons["clearFiltersMenuButton"].exists)
        app.buttons["Favorites Only"].tap()
        XCTAssertTrue(app.buttons["Filters On"].appears(within: 5))
        app.buttons["Filters On"].tap()
        XCTAssertTrue(app.buttons["clearFiltersMenuButton"].appears(within: 5))
        app.buttons["clearFiltersMenuButton"].tap()
        XCTAssertTrue(app.buttons["Sort & Filter"].appears(within: 5))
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
    func testIPadItemDetailsAtLargestTextSize() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Wide screens have room for buttons of different widths.")
        }
        testItemDetailsAtLargestTextSize()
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

        let play = app.buttons["playButton"]
        XCTAssertTrue(play.appears(within: 10))
        let year = app.staticTexts.matching(identifier: "2025").firstMatch
        XCTAssertTrue(year.exists)
        let font = UIFont.preferredFont(
            forTextStyle: .subheadline,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        )
        let yearWidth = ("2025" as NSString).size(withAttributes: [.font: font]).width
        XCTAssertGreaterThanOrEqual(year.frame.width, floor(yearWidth))
        XCTAssertEqual(play.label, "Resume")
        let actions = ["playButton", "startOverButton", "watchedActionButton", "favoriteActionButton", "addToPlaylistButton", "versionButton"]
        for action in actions {
            let button = app.buttons[action]
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertEqual(button.frame.width, play.frame.width, accuracy: 1)
        }
        let watched = app.buttons["watchedActionButton"]
        scrollTo(watched, in: app)
        watched.tap()
        XCTAssertTrue(app.buttons["Mark Unwatched"].appears(within: 5))
        // A finished movie starts from the beginning anyway.
        XCTAssertTrue(app.buttons["Play"].exists)
        XCTAssertFalse(app.buttons["startOverButton"].exists)
    }

    @MainActor
    func testPagesScrollFromTheirLargePicture() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        turnOnItsSide(app)
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        let start = movie.frame.minY
        movie.swipeUp()
        XCTAssertLessThan(movie.frame.minY, start - 50)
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
        XCTAssertTrue(movie.waitForNonExistence(timeout: 15))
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
        // The wide picture above shouldn't push the page past the edges of the screen.
        XCTAssertGreaterThanOrEqual(app.buttons["playButton"].frame.minX, app.frame.minX + 16)
        XCTAssertLessThanOrEqual(app.buttons["playButton"].frame.maxX, app.frame.maxX - 16)
        startOver.tap()
        XCTAssertTrue(app.staticTexts["elapsedTime"].appears(within: 10))
        XCTAssertEqual(app.staticTexts["elapsedTime"].label, "0:00")
        closeVideo(in: app)

        let actor = app.buttons["person-demo-person-1"]
        XCTAssertTrue(startOver.appears(within: 5))
        scrollTo(actor, in: app)
        XCTAssertEqual(actor.label, "Avery Stone, Sam")
        actor.tap()
        XCTAssertTrue(app.navigationBars["Avery Stone"].appears(within: 5))
        XCTAssertTrue(app.buttons["person-title-demo-movie"].appears(within: 5))
        XCTAssertTrue(app.buttons["person-title-demo-series"].exists)
        app.buttons["person-title-demo-series"].tap()
        // A show says which episode is next, and lists its seasons.
        let play = app.buttons["playButton"]
        XCTAssertTrue(play.appears(within: 5))
        XCTAssertEqual(play.label, "Play Season 2, Episode 4")
        let season = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Season 2'")).firstMatch
        scrollTo(season, in: app)
        season.tap()
        XCTAssertTrue(app.navigationBars["Season 2"].appears(within: 5))
    }

    /// A page that opens can also open the next one, wherever someone starts.
    @MainActor
    func testPagesOpenFromFavoritesAndGenres() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        for (tab, link) in [("My Lists", "favorites-list"), ("Browse", "genre-Adventure")] {
            app.tabBars.buttons[tab].tap()
            let list = app.buttons[link]
            XCTAssertTrue(list.appears(within: 5))
            list.tap()
            let movie = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'The Great Adventure'")).firstMatch
            XCTAssertTrue(movie.appears(within: 5))
            movie.tap()
            XCTAssertTrue(app.buttons["playButton"].appears(within: 5), "From \(tab)")
            let actor = app.buttons["Avery Stone, Sam"]
            scrollTo(actor, in: app)
            actor.tap()
            XCTAssertTrue(app.navigationBars["Avery Stone"].appears(within: 5), "From \(tab)")
        }
    }

    @MainActor
    func testAPlaylistTitlePlaysAndItsMenuOpensItsPage() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        app.buttons["My Lists"].firstMatch.tap()
        let playlist = app.buttons["playlist-demo-playlist"]
        XCTAssertTrue(playlist.appears(within: 5))
        playlist.tap()
        let menu = app.buttons["More options for The Great Adventure"]
        XCTAssertTrue(menu.appears(within: 5))
        menu.tap()
        XCTAssertTrue(app.buttons["Show Details"].appears(within: 5))
        app.buttons["Show Details"].tap()
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
        let actor = app.buttons["Avery Stone, Sam"]
        scrollTo(actor, in: app)
        actor.tap()
        XCTAssertTrue(app.navigationBars["Avery Stone"].appears(within: 5), "Pages open from here as well")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(actor.appears(within: 5))
        app.navigationBars.buttons.firstMatch.tap()
        let play = app.buttons["Play The Great Adventure"]
        XCTAssertTrue(play.appears(within: 5))
        play.tap()
        XCTAssertTrue(app.staticTexts["Demo playback"].appears(within: 10))
    }

    @MainActor
    func testAddingTitlesFromInsideANewPlaylist() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.tabBars.buttons["My Lists"].appears(within: 10))
        app.tabBars.buttons["My Lists"].tap()
        app.buttons["new-playlist-button"].tap()
        typeText("Road Trip", into: app.alerts.textFields.firstMatch, app: app)
        app.alerts.buttons["Create"].tapWhenStill()
        let playlist = app.staticTexts["Road Trip"]
        XCTAssertTrue(playlist.appears(within: 5))
        playlist.tap()

        app.buttons["add-titles"].tap()
        let movie = app.buttons["add-demo-movie"]
        XCTAssertTrue(movie.appears(within: 5))
        movie.tap()
        let added = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Added'"), object: movie)
        XCTAssertEqual(XCTWaiter.wait(for: [added], timeout: 15), .completed)
        typeText("road", into: app.searchFields.firstMatch, app: app)
        let episode = app.buttons["add-demo-episode-2"]
        XCTAssertTrue(episode.appears(within: 5))
        episode.tap()
        app.buttons["finishAddingButton"].tap()

        XCTAssertTrue(app.buttons["play-all-playlist"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["The Great Adventure"].exists)
        XCTAssertTrue(app.staticTexts["The Road Ahead"].exists)
        XCTAssertTrue(app.buttons["add-titles"].exists)
    }

    @MainActor
    func testChoosingAVersionIsRemembered() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openMoviePage(in: app)
        let version = app.buttons["versionButton"]
        XCTAssertTrue(version.appears(within: 10))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "page"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let smaller = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Smaller'")).firstMatch
        version.tap()
        XCTAssertTrue(smaller.appears(within: 5))
        XCTAssertTrue(app.buttons["Automatic"].exists)
        let menu = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        menu.name = "menu"
        menu.lifetime = .keepAlways
        add(menu)
        smaller.tap()
        XCTAssertTrue(version.waitForLabel(containing: "Smaller"))

        app.terminate()
        app.launchArguments.append("-ui-testing-keep-saved-choices")
        app.launch()
        openMoviePage(in: app)
        XCTAssertTrue(version.waitForLabel(containing: "Smaller"))
        // The next test starts with the automatic choice again.
        version.tap()
        app.buttons["Automatic"].tap()
        XCTAssertTrue(version.waitForLabel(containing: "Automatic"))
    }

    @MainActor
    func testDownloadingAMovieAndRemovingIt() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        openMoviePage(in: app)
        let download = app.buttons["downloadButton"]
        XCTAssertTrue(download.appears(within: 5))
        scrollTo(download, in: app)
        download.tap()
        let question = app.alerts["Choose a Language"]
        XCTAssertTrue(question.appears(within: 5))
        attachScreenshot(named: "download-language")
        question.buttons["Spanish"].tap()
        // On a busy machine, the sample download takes far longer than its usual few seconds.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Downloaded'")).firstMatch.appears(within: 120))

        openDownloads(in: app)
        let row = app.buttons["download-demo-movie"]
        XCTAssertTrue(row.appears(within: 5))
        XCTAssertTrue(app.staticTexts["Space Used"].exists || app.otherElements["downloads-space"].exists)
        row.tap()
        XCTAssertTrue(app.buttons["playPauseButton"].appears(within: 10))
        closeVideo(in: app)

        XCTAssertTrue(row.appears(within: 5))
        row.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.appears(within: 5))
        alert.buttons["Remove"].tap()
        XCTAssertTrue(app.staticTexts["No downloads yet"].appears(within: 5))
    }

    @MainActor
    func testDownloadingASeasonThatCanBePaused() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-slow-downloads"])
        let show = app.buttons["recently-added-demo-series"]
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        scrollTo(show, in: app)
        show.tap()
        let seasonPage = app.staticTexts["Season 2"]
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
        scrollTo(seasonPage, in: app)
        seasonPage.tap()
        let season = app.buttons["download-season"]
        XCTAssertTrue(season.appears(within: 5))
        season.tap()
        XCTAssertTrue(season.waitForNonExistence(timeout: 15), "Everything in the season is on its way")

        openDownloads(in: app)
        let control = app.buttons["download-control-demo-episode"]
        XCTAssertTrue(control.appears(within: 5))
        XCTAssertTrue(control.waitForLabel(containing: "Pause"))
        control.tap()
        XCTAssertTrue(control.waitForLabel(containing: "Resume Download"))
        XCTAssertTrue(app.staticTexts["Paused"].exists)
        control.tap()
        XCTAssertTrue(control.waitForLabel(containing: "Pause"))
    }

    @MainActor
    private func openDownloads(in app: XCUIApplication) {
        app.tabBars.buttons["My Lists"].tap()
        let downloads = app.buttons["downloads-list"]
        XCTAssertTrue(downloads.appears(within: 5))
        downloads.tap()
    }

    @MainActor
    private func openMoviePage(in app: XCUIApplication) {
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        movie.press(forDuration: 1)
        let details = app.buttons["Show Details"]
        XCTAssertTrue(details.appears(within: 5))
        details.tap()
    }

    @MainActor
    func testBrowsingByGenre() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.tabBars.buttons["Browse"].appears(within: 10))
        app.tabBars.buttons["Browse"].tap()
        let genre = app.buttons["genre-Adventure"]
        XCTAssertTrue(genre.appears(within: 5))
        genre.tap()
        XCTAssertTrue(app.navigationBars["Adventure"].appears(within: 5))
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
        XCTAssertGreaterThanOrEqual(play.frame.width.rounded(), 44)
        XCTAssertGreaterThanOrEqual(play.frame.height.rounded(), 44)

        if largestText {
            XCTAssertGreaterThan(play.frame.height, 50)
            XCTAssertGreaterThan(play.frame.width, 200)
        }
        let itemMenu = app.buttons["More options for The Great Adventure"]
        XCTAssertTrue(itemMenu.exists)
        XCTAssertGreaterThanOrEqual(itemMenu.frame.width.rounded(), 44)
        XCTAssertGreaterThanOrEqual(itemMenu.frame.height.rounded(), 44)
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
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 5))
        XCTAssertFalse(app.otherElements["home-notice"].exists)
    }

    @MainActor
    func testALibraryStaysWhenTheConnectionIsLost() {
        continueAfterFailure = false
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-connection-lost"])
        let library = app.buttons["home-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        library.tap()
        let movie = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'The Great Adventure'")).firstMatch
        XCTAssertTrue(movie.appears(within: 10))
        app.navigationBars.buttons["Home"].tap()
        XCTAssertTrue(library.appears(within: 5))
        library.tap()
        XCTAssertTrue(app.staticTexts["This is what was here last time."].appears(within: 10))
        XCTAssertTrue(movie.exists)
        XCTAssertTrue(app.buttons["notice-retry"].exists)
        attachScreenshot(named: "connection-lost")

        // What was saved can still be found.
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.appears(within: 5))
        typeText("great adv", into: field, app: app)
        XCTAssertTrue(app.buttons["search-result-demo-movie"].appears(within: 10))
        XCTAssertTrue(app.buttons["notice-retry"].exists)
        attachScreenshot(named: "connection-lost-search")
    }

    @MainActor
    func testHomeExplainsEmptyLibrary() {
        let app = launchApp(signedIn: true, extraArguments: ["-ui-testing-no-libraries"])

        XCTAssertTrue(app.staticTexts["Nothing to watch yet"].appears(within: 10))
        XCTAssertTrue(app.buttons["empty-library-retry"].exists)
        XCTAssertFalse(app.staticTexts["Loading your library…"].exists)
    }

    @MainActor
    func testSearchSuggestsSomethingBeforeTyping() {
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        app.tabBars.buttons["Search"].tap()
        let suggestion = app.buttons["search-suggestion-demo-episode"]
        XCTAssertTrue(suggestion.appears(within: 5))
        suggestion.tap()
        XCTAssertTrue(app.buttons["watchedActionButton"].appears(within: 5))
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
        XCTAssertTrue(app.buttons["watchedActionButton"].appears(within: 5))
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

private extension XCUIElement {
    @MainActor
    func waitForLabel(containing text: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: self)
        return XCTWaiter.wait(for: [expectation], timeout: 15) == .completed
    }
}
