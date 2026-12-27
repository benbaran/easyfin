import Foundation

/// Whether someone can play things: during the free trial, and for good after buying the app once.
public enum AppAccess: Equatable, Sendable {
    /// The trial starts with the first thing someone plays, not when they get the app.
    case notStarted
    case trial(daysLeft: Int)
    case ended
    case bought

    public static let trialDays = 30
    /// Early enough to decide in peace, late enough not to nag.
    static let reminderDays = 3

    public init(isBought: Bool, trialStart: Date?, now: Date = .now) {
        guard !isBought else {
            self = .bought
            return
        }
        guard let trialStart else {
            self = .notStarted
            return
        }
        let day: TimeInterval = 24 * 60 * 60
        let left = trialStart.addingTimeInterval(day * Double(Self.trialDays)).timeIntervalSince(now)
        // A clock that was wrong when the trial started must not make it longer.
        self = left > 0 ? .trial(daysLeft: min(Int((left / day).rounded(.up)), Self.trialDays)) : .ended
    }

    /// How many days are left, once that's worth a mention.
    public var daysToMention: Int? {
        guard case .trial(let daysLeft) = self, daysLeft <= Self.reminderDays else { return nil }
        return daysLeft
    }
}
