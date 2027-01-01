import Observation

/// Counts down to the moment when playback should stop by itself.
@MainActor
@Observable
final class SleepClock {
    private(set) var timer = SleepTimer.off
    private var countdown: Task<Void, Never>?
    /// The item that ended with the timer. Nothing follows it until the viewer chooses something.
    private var lastItemID: String?
    /// Tests use a shorter one.
    private let minute: Duration

    init(minute: Duration) {
        self.minute = minute
    }

    /// Whether nothing may follow what just ended.
    var isAsleep: Bool { lastItemID != nil }

    func set(_ timer: SleepTimer, whenOver fallAsleep: @escaping @MainActor () -> Void) {
        countdown?.cancel()
        countdown = nil
        self.timer = timer
        guard case .minutes(let minutes) = timer else { return }
        countdown = Task { [weak self, minute] in
            try? await Task.sleep(for: minute * minutes)
            guard !Task.isCancelled, let self else { return }
            self.timer = .off
            countdown = nil
            fallAsleep()
        }
    }

    /// - Returns: Whether the timer was waiting for this item to end.
    func itemEnded(_ itemID: String) -> Bool {
        guard timer == .endOfItem else { return false }
        timer = .off
        lastItemID = itemID
        return true
    }

    /// The viewer chose something.
    func wakeUp() {
        lastItemID = nil
    }
}
