import XCTest

/// Pictures of every main screen, which the nightly run keeps so a change in layout is easy to spot.
/// `CINEWISP_PHOTOGRAPHS=1 make ui-test TEST=PhotographUITests` takes them on this computer.
extension XCTestCase {
    /// Pull requests skip the pictures to stay fast.
    func requirePhotographs() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CINEWISP_PHOTOGRAPHS"] == "1", "Pictures are taken every night.")
    }

    /// Takes the picture once the screen has stopped changing, so posters have arrived and nothing is still sliding.
    @MainActor
    func photograph(_ name: String, _ screen: some XCUIScreenshotProviding = XCUIScreen.main) {
        var picture = screen.screenshot()
        let deadline = Date(timeIntervalSinceNow: 5)
        while Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
            let next = screen.screenshot()
            let isStill = next.pngRepresentation == picture.pngRepresentation
            picture = next
            if isStill { break }
        }
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = "photograph-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
