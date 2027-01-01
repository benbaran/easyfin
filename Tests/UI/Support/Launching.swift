import XCTest

extension XCUIApplication {
    /// GitHub's machines sometimes can't close the app that the last test left open, or don't get as far as starting it.
    /// Anything that goes wrong in the app itself happens again the second time.
    @MainActor
    func launchOnAnyMachine() {
        var hasTrouble = false
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { issue in
            guard ["does not have a process ID", "Failed to terminate"].contains(where: issue.compactDescription.contains) else {
                return false
            }
            hasTrouble = true
            return true
        }
        XCTExpectFailure("The machine didn't start the app.", options: options) {
            launch()
        }
        // An app that couldn't be closed still shows what the last test did.
        if hasTrouble || state == .notRunning {
            launch()
        }
    }
}
