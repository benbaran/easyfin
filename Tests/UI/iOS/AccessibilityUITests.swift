import XCTest

/// What people who listen to the screen, or find small buttons hard to hit, depend on.
final class AccessibilityUITests: UITestCase {
    /// Small tap areas and unnamed buttons are easy to add by accident and hard to notice.
    @MainActor
    func testMainScreensAreEasyToTapAndNamed() throws {
        let app = launchApp(signedIn: true)
        XCTAssertTrue(app.buttons["continue-watching-demo-movie"].appears(within: 10))
        try audit(app)
        app.buttons["Browse"].firstMatch.tap()
        XCTAssertTrue(app.buttons["browse-library-demo-music-library"].appears(within: 5))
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
    func testTitlePagesAndInvitingAreEasyToTapAndNamed() throws {
        let app = launchApp(signedIn: true)
        let show = app.buttons["next-up-demo-episode"]
        XCTAssertTrue(show.appears(within: 10))
        XCTAssertEqual(show.label, "A New Beginning, The Great Story, Season 2, Episode 4, 45 minutes")
        let movie = app.buttons["recently-added-demo-movie"]
        scrollTo(movie, in: app)
        XCTAssertEqual(movie.label, "The Great Adventure, 2025, 18 minutes, Favorite")
        movie.tap()
        XCTAssertTrue(app.buttons["playButton"].appears(within: 5))
        XCTAssertEqual(app.buttons["versionButton"].label, "Version, Automatic")
        try audit(app)
        app.navigationBars.buttons["Home"].tap()
        openProfile(in: app)
        let invite = app.buttons["invite-someone"]
        XCTAssertTrue(invite.appears(within: 5))
        invite.tap()
        XCTAssertTrue(app.textFields["inviteNameField"].appears(within: 5))
        try audit(app)
    }

    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription])
    }
}
