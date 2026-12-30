import XCTest

final class PhotographUITests: MacTestCase {
    func testPhotographsOfEveryMainScreen() throws {
        try requirePhotographs()
        var app = launchApp(signedIn: false)
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].firstMatch.waitForExistence(timeout: 20))
        photograph("01-connect", app.windows.firstMatch)
        app.terminate()

        app = launchApp()
        photograph("02-home", app.windows["Home"])
        for (number, page) in [("03", "Movies"), ("04", "Shows"), ("05", "Music"), ("06", "Favorites"), ("07", "Downloads")] {
            app.descendants(matching: .any)["sidebar-\(page)"].firstMatch.click()
            XCTAssertTrue(app.windows[page].waitForExistence(timeout: 10))
            photograph("\(number)-\(page.lowercased())", app.windows[page])
        }
        app.typeKey("f", modifierFlags: .command)
        app.typeText("adventure")
        XCTAssertTrue(app.descendants(matching: .any)["search-result-demo-movie"].firstMatch.waitForExistence(timeout: 10))
        photograph("08-search", app.windows.firstMatch)
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.windows["Watching"].waitForExistence(timeout: 10))
        photograph("09-settings", app.windows["Watching"])
        app.typeKey("w", modifierFlags: .command)

        app.descendants(matching: .any)["sidebar-Home"].firstMatch.click()
        app.descendants(matching: .any)["continue-watching-demo-movie"].firstMatch.click()
        let player = app.windows["The Great Adventure"]
        XCTAssertTrue(player.waitForExistence(timeout: 10))
        photograph("10-player", player)
    }
}
