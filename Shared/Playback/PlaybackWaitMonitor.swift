import CinewispCore
import Foundation
import Observation

/// Watches a video that isn't moving: finds out why, says so, and speaks up when waiting no longer helps.
@MainActor
@Observable
final class PlaybackWaitMonitor {
    /// What the player knows about the video it's waiting for.
    struct Conditions {
        /// Whether the viewer already saw some of it, so only the next part is missing.
        var hasPlayed = false
        var isConverting = false
        var isReconnecting = false
        /// Whether opening the video again may help, instead of making the library start over.
        var canOpenAgain = false
        /// How much of the video is here, in seconds.
        var received = 0.0
        /// How much of it comes right after the moment the video stands at, in seconds.
        var ready = 0.0
        /// Whether that goes on until the end, so waiting longer brings nothing.
        var isRestReady = false
        /// How often the library answered that it can't send a part of this video.
        var refusals = 0
    }

    enum Trouble {
        /// Enough is here to go on, but the system holds it back because the rest arrives slowly.
        case heldBack
        /// The library keeps answering that it can't send the video.
        case refused
        /// Nothing has arrived for a while, but it may if the app asks again.
        case stuck
        /// Nothing has arrived for so long that nothing will.
        case tooSlow
    }

    /// `nil` while the video plays, and for the first moment of every wait, which needs no explanation.
    private(set) var wait: PlaybackWait?
    private(set) var isLong = false

    private static let secondsUntilLong = 8
    private static let secondsUntilStuck = 15
    private static let secondsUntilHeldBack = 20
    private static let secondsWorthPlaying = 10.0
    private static let secondsBetweenChecks = 8
    /// One missing part is skipped by the player, and a busy library may recover within a few seconds.
    private static let refusalsAllowed = 1
    private static let secondsUntilRefused = 5

    /// Tests use a shorter one.
    private let second: Duration
    /// How many seconds nothing may arrive.
    private let patience: Int
    private let isOffline: @MainActor () -> Bool
    private var task: Task<Void, Never>?
    private var check: Task<Void, Never>?
    private var isReachable = true

    init(second: Duration, patience: Int, isOffline: @escaping @MainActor () -> Bool) {
        self.second = second
        self.patience = patience
        self.isOffline = isOffline
    }

    /// Does nothing when a wait is already being watched, so one that goes through several steps counts as one.
    func begin(
        conditions: @escaping @MainActor () -> Conditions,
        isLibraryAnswering: @escaping @MainActor () async -> Bool,
        onTrouble: @escaping @MainActor (Trouble) -> Void
    ) {
        guard task == nil else { return }
        isReachable = true
        task = Task { [weak self, second] in
            var progress = Progress(received: conditions().received)
            while true {
                try? await Task.sleep(for: second)
                guard !Task.isCancelled, let self else { return }
                let now = conditions()
                if let trouble = self.look(at: now, progress: &progress, isLibraryAnswering: isLibraryAnswering) {
                    onTrouble(trouble)
                }
            }
        }
    }

    func end() {
        task?.cancel()
        task = nil
        check?.cancel()
        check = nil
        wait = nil
        isLong = false
    }

    private struct Progress {
        var received: Double
        var seconds = 0
        var secondsWithoutNews = 0
        var isStuck = false
    }

    private func look(
        at now: Conditions,
        progress: inout Progress,
        isLibraryAnswering: @escaping @MainActor () async -> Bool
    ) -> Trouble? {
        progress.seconds += 1
        progress.secondsWithoutNews += 1
        if now.received != progress.received {
            progress.received = now.received
            progress.secondsWithoutNews = 0
            progress.isStuck = false
            isReachable = true
        }
        let isOffline = isOffline()
        if isOffline {
            // Waiting is all anyone can do, so it isn't held against the library.
            progress.secondsWithoutNews = 0
        } else if progress.secondsWithoutNews % Self.secondsBetweenChecks == Self.secondsBetweenChecks / 2 {
            check?.cancel()
            check = Task { [weak self] in
                let isAnswering = await isLibraryAnswering()
                guard !Task.isCancelled else { return }
                self?.isReachable = isAnswering
            }
        }
        wait = PlaybackWait(
            isOffline: isOffline,
            isReachable: isReachable,
            isReconnecting: now.isReconnecting,
            isConverting: now.isConverting,
            hasPlayed: now.hasPlayed
        )
        isLong = progress.seconds >= Self.secondsUntilLong
        if progress.seconds >= Self.secondsUntilHeldBack, now.isRestReady || now.ready >= Self.secondsWorthPlaying {
            return .heldBack
        }
        if now.refusals > Self.refusalsAllowed, progress.secondsWithoutNews >= Self.secondsUntilRefused {
            return .refused
        }
        // A small library can take more than a minute to convert a part of a large video. Opening it again would throw
        // that work away.
        let isWorking = now.isConverting && isReachable
        if progress.secondsWithoutNews >= (isWorking ? patience * 2 : patience) {
            return .tooSlow
        }
        guard now.canOpenAgain, !progress.isStuck,
              progress.secondsWithoutNews >= (isWorking ? patience : Self.secondsUntilStuck) else { return nil }
        progress.isStuck = true
        return .stuck
    }
}
