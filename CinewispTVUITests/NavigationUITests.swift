import CoreImage
import UIKit
import XCTest

final class NavigationUITests: XCTestCase {
    @MainActor
    func testHelpAndPrivacyBeforeAndAfterSignIn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        let help = app.buttons["helpAndPrivacyButton"]
        moveDownUntilFocused(help)
        XCUIRemote.shared.press(.select)

        let support = app.images["helpCode-support"]
        let privacy = app.images["helpCode-privacy"]
        XCTAssertTrue(support.appears(within: 10))
        XCTAssertTrue(privacy.exists)
        XCTAssertEqual(try decodedCode(support), "https://benbaran.github.io/easyfin/#support")
        XCTAssertEqual(try decodedCode(privacy), "https://benbaran.github.io/easyfin/privacy.html")
        XCTAssertFalse(app.staticTexts["https://benbaran.github.io/easyfin/privacy.html"].exists)
        let details = app.buttons["helpDetailsButton"]
        moveDownUntilFocused(details)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["helpAddress-privacy"].appears(within: 5))
        XCUIRemote.shared.press(.menu)

        moveUpUntilFocused(server)
        XCUIRemote.shared.press(.select)
        focusHomeTab(in: app)
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        assertFocused(app.buttons["Profile"])
        let helpCell = app.cells.containing(.button, identifier: "helpAndPrivacyButton").firstMatch
        moveDownUntilFocused(helpCell)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.images["helpCode-support"].appears(within: 10))
        XCTAssertTrue(app.images["helpCode-privacy"].exists)
        XCUIRemote.shared.press(.menu)
    }

    @MainActor
    func testPreviouslyAttemptedDiscoveryStillFindsServer() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing", "-ApplePersistenceIgnoreState", "YES",
            "-easyfin.initialDiscoveryAttempted.v2", "YES"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].appears(within: 10))
        XCTAssertTrue(app.staticTexts["Cinewisp"].exists)
        XCTAssertFalse(app.buttons["cancelProfileSetupButton"].exists)
        assertFocused(app.buttons["confirmDiscoveredServerButton"])
    }

    @MainActor
    func testCanEnterDetailsWhileDiscoveryContinues() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ui-testing-slow-discovery", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        let manual = app.buttons["manualDuringDiscoveryButton"]
        XCTAssertTrue(manual.appears(within: 5))
        assertFocused(manual)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields["serverAddressField"].appears(within: 5))
        let find = app.buttons["findServerButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: find)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 40), .completed)
        XCTAssertTrue(app.textFields["serverAddressField"].exists)
        XCTAssertFalse(app.buttons["confirmDiscoveredServerButton"].exists)
    }

    @MainActor
    func testDiscoveredServerIsRememberedAndRetriedAfterBeingUnavailable() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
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
    }

    @MainActor
    func testHomePlaybackAndMenu() {
        let app = launchSignedInApp()

        let resume = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(resume.appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: resume
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        XCUIRemote.shared.press(.select)

        // The system's player names its controls differently in each version, so look for what people read.
        func control(_ name: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        }
        XCTAssertTrue(opensPlaybackBar(in: app))
        XCTAssertTrue(control("The Great Adventure").exists)
        for name in ["Subtitles", "Audio", "Playback Speed", "Video Quality", "Sleep Timer"] {
            XCTAssertTrue(control(name).exists, "\(name) should be in the playback bar")
        }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(control("Off").appears(within: 5))
        XCTAssertTrue(control("Largest").exists)
        for _ in 0..<5 where !resume.exists || !resume.isHittable {
            XCUIRemote.shared.press(.menu)
            sleep(1)
        }
        XCTAssertTrue(resume.appears(within: 10))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: resume
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
    }

    @MainActor
    func testVersionsAreOfferedOnTheTitlePage() {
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
    func testPlayButtonStartsTheHighlightedTitle() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(opensPlaybackBar(in: app))
    }

    @MainActor
    func testPlayButtonStartsTheTitleOnItsPage() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        moveDownUntilFocused(movie)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["heroDetailsButton"])
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["addToPlaylistButton"].appears(within: 10))
        // The page ignores presses until it has finished sliding in.
        assertFocused(app.buttons["playButton"])
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(opensPlaybackBar(in: app))
    }

    /// Opens the playback bar, which is only there while a video is.
    @MainActor
    private func opensPlaybackBar(in app: XCUIApplication) -> Bool {
        // Skip Recap holds focus until it's used, and the system doesn't describe it to tests.
        sleep(3)
        XCUIRemote.shared.press(.select)
        // The player ignores presses until it has taken focus, and some versions list the playback bar's buttons
        // while it's hidden, so highlighting Subtitles, its first button, is what shows that it's open.
        let subtitles = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Subtitles' AND hasFocus == true")).firstMatch
        for _ in 0..<5 where !subtitles.exists {
            XCUIRemote.shared.press(.up)
            _ = subtitles.appears(within: 2)
        }
        return subtitles.exists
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
        XCTAssertTrue(app.buttons["Play S2 E4"].appears(within: 10))
        assertFocused(app.buttons["Play S2 E4"])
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
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["The Great Adventure"].appears(within: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(library.appears(within: 10))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: library
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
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
        XCTAssertTrue(server.waitForNonExistence(timeout: 5))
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

    @MainActor
    func testMusicBrowsingAndQueueWithRemote() {
        continueAfterFailure = false
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        let library = app.buttons["browse-library-demo-library"]
        XCTAssertTrue(library.appears(within: 10))
        XCUIRemote.shared.press(.down)
        assertFocused(library)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        let music = app.buttons["browse-library-demo-music-library"]
        assertFocused(music)
        XCUIRemote.shared.press(.select)
        let artists = app.buttons["music-artists"]
        XCTAssertTrue(artists.appears(within: 5))
        assertFocused(app.buttons["music-albums"])
        moveDownUntilFocused(artists)
        XCUIRemote.shared.press(.select)
        let artist = app.buttons["music-artist-demo-artist"]
        XCTAssertTrue(artist.appears(within: 5))
        assertFocused(artist)
        XCUIRemote.shared.press(.select)
        let album = app.buttons["music-album-demo-album"]
        XCTAssertTrue(album.appears(within: 5))
        assertFocused(album)
        XCUIRemote.shared.press(.select)
        let playAll = app.buttons["music-play-all"]
        XCTAssertTrue(playAll.appears(within: 5))
        let playAllCell = app.cells.containing(.button, identifier: "music-play-all").firstMatch
        assertFocused(playAllCell)
        XCUIRemote.shared.press(.select)
        let playing = app.staticTexts["music-now-playing"]
        XCTAssertTrue(playing.appears(within: 10))
        XCTAssertEqual(playing.label, "First Light")
        let pause = app.buttons["music-play-pause"]
        assertFocused(pause)
        let start = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        start.lifetime = .keepAlways
        add(start)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(pause.label.contains("Play"))
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(pause.label.contains("Pause"))
        XCUIRemote.shared.press(.right)
        let next = app.buttons["music-next"]
        assertFocused(next)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(playing.label, "Open Sky")
        let shuffle = app.buttons["music-shuffle"]
        for _ in 0..<3 where !shuffle.hasFocus {
            // The highlight moves to whichever option is closest.
            XCUIRemote.shared.press(app.buttons["music-play-pause"].hasFocus || next.hasFocus ? .down : .left)
            waitBriefly(for: shuffle)
        }
        assertFocused(shuffle)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Shuffle: On"].appears(within: 5) || shuffle.label.contains("On"))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(playAll.appears(within: 5))
        assertFocused(playAllCell)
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
        XCTAssertTrue(rename.waitForNonExistence(timeout: 5))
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

    @MainActor
    func testIncompleteServerSetupExplainsNextStep() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing",
            "-ui-testing-incomplete-setup",
            "-ApplePersistenceIgnoreState",
            "YES"
        ]
        app.launch()

        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        assertFocused(server)
        XCUIRemote.shared.press(.select)

        let setupMessage = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'finish its initial setup'")
        ).firstMatch
        XCTAssertTrue(setupMessage.appears(within: 5))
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
    func testMusicOpensAllSongs() {
        let app = launchSignedInApp()
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.right)
        moveDownUntilFocused(app.buttons["browse-library-demo-library"])
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        assertFocused(app.buttons["browse-library-demo-music-library"])
        XCUIRemote.shared.press(.select)
        let songs = app.buttons["music-songs"]
        XCTAssertTrue(app.buttons["music-home-demo-album"].appears(within: 5))
        moveDownUntilFocused(songs)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["First Light"].appears(within: 5))
    }

    @MainActor
    func testBlockedPurchasesAreExplained() {
        let app = launchSignedInApp(extraArguments: ["-ui-testing-trial-new", "-ui-testing-purchases-blocked"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        assertFocused(movie)
        XCUIRemote.shared.press(.select)
        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        assertFocused(start)
        XCUIRemote.shared.press(.select)
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Purchases are turned off on this device'"))
        XCTAssertTrue(message.firstMatch.appears(within: 5))
        assertFocused(start)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "offer-blocked"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testTheTrialStartsWithTheFirstVideo() {
        let app = launchSignedInApp(extraArguments: ["-ui-testing-trial-new"])
        let movie = app.buttons["continue-watching-demo-movie"]
        XCTAssertTrue(movie.appears(within: 10))
        focusHomeTab(in: app)
        XCUIRemote.shared.press(.down)
        assertFocused(movie)
        XCUIRemote.shared.press(.select)
        let start = app.buttons["startTrialButton"]
        XCTAssertTrue(start.appears(within: 5))
        assertFocused(start)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "offer-new"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        // The Back button closes the offer, and nothing plays.
        XCUIRemote.shared.press(.menu)
        assertFocused(movie)
        XCUIRemote.shared.press(.select)
        assertFocused(start)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(start.waitForNonExistence(timeout: 5))
        XCTAssertFalse(movie.isHittable)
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

    @MainActor
    private func launchSignedInApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ApplePersistenceIgnoreState", "YES"] + extraArguments
        app.launch()
        let server = app.buttons["confirmDiscoveredServerButton"]
        XCTAssertTrue(server.appears(within: 10))
        assertFocused(server)
        XCUIRemote.shared.press(.select)
        return app
    }

    @MainActor
    private func decodedCode(_ element: XCUIElement) throws -> String? {
        let detector = try XCTUnwrap(CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        // The code exists before it can be read: its screen is still appearing, and GitHub's simulators can show
        // the startup logo over everything for their first few minutes.
        let deadline = Date(timeIntervalSinceNow: 150)
        repeat {
            let image = try XCTUnwrap(element.screenshot().image.cgImage)
            let feature = detector.features(in: CIImage(cgImage: image)).first as? CIQRCodeFeature
            if let message = feature?.messageString {
                return message
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while Date() < deadline
        return nil
    }

    @MainActor
    private func focusHomeTab(in app: XCUIApplication) {
        let home = app.buttons["Home"]
        if !home.hasFocus {
            XCUIRemote.shared.press(.up)
        }
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: home
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed)
    }

    @MainActor
    private func assertFocused(_ element: XCUIElement) {
        if element.exists && element.hasFocus { return }
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasFocus == true"),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed, "Expected focus on \(element.identifier)")
    }

    /// Focus moves shortly after a press. Checking too early sends an extra press that overshoots the target.
    @MainActor
    private func waitBriefly(for element: XCUIElement) {
        let deadline = Date(timeIntervalSinceNow: 0.5)
        while !element.hasFocus && Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    @MainActor
    private func moveDownUntilFocused(_ element: XCUIElement) {
        for _ in 0..<10 {
            if element.hasFocus { return }
            XCUIRemote.shared.press(.down)
            waitBriefly(for: element)
        }
        assertFocused(element)
    }

    @MainActor
    private func moveUpUntilFocused(_ element: XCUIElement) {
        for _ in 0..<6 {
            if element.hasFocus { return }
            XCUIRemote.shared.press(.up)
            waitBriefly(for: element)
        }
        assertFocused(element)
    }
}

private extension XCUIElement {
    /// `waitForExistence` pauses for about a second even when the element is already there.
    @MainActor
    func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }
}
