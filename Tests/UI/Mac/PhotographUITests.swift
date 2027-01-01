import XCTest

final class PhotographUITests: MacTestCase {
    func testPhotographsOfEveryMainScreen() throws {
        try requirePhotographs()
        let app = launchApp(signedIn: false)
        XCTAssertTrue(app.buttons["confirmDiscoveredServerButton"].firstMatch.waitForExistence(timeout: 20))
        photograph("01-connect", app.windows.firstMatch)
        app.terminate()
        photographLibrary(suffix: "", arguments: [])
        photographLibrary(suffix: "-dark", arguments: ["-ui-testing-dark"])
    }

    private func photographLibrary(suffix: String, arguments: [String]) {
        let app = launchApp(arguments: arguments)
        let isDark = arguments.contains("-ui-testing-dark")
        XCTAssertEqual(try brightness(of: app.windows["Home"]) < 0.5, isDark, "The pictures should show the right appearance")
        photograph("02-home\(suffix)", app.windows["Home"])
        for (number, page) in [("03", "Movies"), ("04", "Shows"), ("05", "Music"), ("06", "Favorites"), ("07", "Downloads")] {
            app.descendants(matching: .any)["sidebar-\(page)"].firstMatch.click()
            XCTAssertTrue(app.windows[page].waitForExistence(timeout: 10))
            photograph("\(number)-\(page.lowercased())\(suffix)", app.windows[page])
        }
        app.typeKey("f", modifierFlags: .command)
        app.typeText("adventure")
        let result = app.descendants(matching: .any)["search-result-demo-movie"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        photograph("08-search\(suffix)", app.windows.firstMatch)
        result.click()
        XCTAssertTrue(app.windows["The Great Adventure"].waitForExistence(timeout: 10))
        photograph("11-title\(suffix)", app.windows["The Great Adventure"])
        openWatchingSettings(in: app)
        photograph("09-settings\(suffix)", app.windows["Watching"])
        app.typeKey("w", modifierFlags: .command)

        app.descendants(matching: .any)["sidebar-Home"].firstMatch.click()
        app.descendants(matching: .any)["continue-watching-demo-movie"].firstMatch.click()
        let player = app.windows["The Great Adventure"]
        XCTAssertTrue(player.waitForExistence(timeout: 10))
        photograph("10-player\(suffix)", player)
        app.typeKey("w", modifierFlags: .command)
        photographSmallestWindow(suffix: suffix, in: app)
        app.terminate()
    }

    private func photographSmallestWindow(suffix: String, in app: XCUIApplication) {
        let home = app.windows["Home"]
        let corner = home.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -1, dy: -1))
        corner.click(forDuration: 0.2, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)))
        photograph("12-small-home\(suffix)", home)
        app.descendants(matching: .any)["sidebar-Movies"].firstMatch.click()
        app.buttons["The Great Adventure, 2025, 18 minutes, Favorite"].firstMatch.click()
        XCTAssertTrue(app.windows["The Great Adventure"].waitForExistence(timeout: 10))
        photograph("13-small-title\(suffix)", app.windows["The Great Adventure"])
    }

    /// The average of the whole window, from 0 for black to 1 for white.
    private func brightness(of window: XCUIElement) throws -> Double {
        let picture = try XCTUnwrap(window.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        var average: UInt8 = 0
        let context = try XCTUnwrap(CGContext(
            data: &average, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Double(average) / 255
    }
}
