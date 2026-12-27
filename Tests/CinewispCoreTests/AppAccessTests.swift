import CinewispCore
import Foundation
import Testing

struct AppAccessTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func theTrialLastsThirtyDaysFromTheFirstVideo() {
        #expect(AppAccess(isBought: false, trialStart: nil) == .notStarted)
        #expect(access(afterDays: 0) == .trial(daysLeft: 30))
        #expect(access(afterDays: 0.5) == .trial(daysLeft: 30))
        #expect(access(afterDays: 29.9) == .trial(daysLeft: 1))
        #expect(access(afterDays: 30) == .ended)
        #expect(access(afterDays: -400) == .trial(daysLeft: 30))
    }

    @Test
    func buyingEndsAllQuestions() {
        #expect(AppAccess(isBought: true, trialStart: nil) == .bought)
        #expect(AppAccess(isBought: true, trialStart: .distantPast) == .bought)
    }

    @Test
    func onlyTheLastDaysAreWorthAMention() {
        #expect(access(afterDays: 26.9).daysToMention == nil)
        #expect(access(afterDays: 27).daysToMention == 3)
        #expect(access(afterDays: 29.5).daysToMention == 1)
        #expect(access(afterDays: 31).daysToMention == nil)
        #expect(AppAccess.bought.daysToMention == nil)
    }

    private func access(afterDays days: Double) -> AppAccess {
        AppAccess(isBought: false, trialStart: start, now: start.addingTimeInterval(days * 86_400))
    }
}
