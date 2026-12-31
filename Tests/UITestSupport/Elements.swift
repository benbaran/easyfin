import XCTest

extension XCUIElement {
    /// `waitForExistence` pauses for about a second even when the element is already there.
    @MainActor
    func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }
}
