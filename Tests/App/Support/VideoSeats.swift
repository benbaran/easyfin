import Foundation
import Testing

/// Lets only a few tests with a video run at once. Apple's player opens at most 32 videos at a time. With more, the
/// whole app stands still until one of them gives up, even in tests that have nothing to do with videos.
struct VideoSeats: SuiteTrait, TestTrait, TestScoping {
    @MainActor
    final class Row {
        static let short = Row(8)
        /// For videos that run into trouble, which is a matter of time. GitHub's computers have so few processors that
        /// several at once all stand still.
        static let troubled = Row(ProcessInfo.processInfo.activeProcessorCount < 8 ? 1 : 6)

        private var free: Int

        private init(_ seats: Int) { free = seats }

        func sit() async throws {
            while free < 1 {
                try await Task.sleep(for: .milliseconds(10))
            }
            free -= 1
        }

        func leave() { free += 1 }
    }

    let isRecursive = true
    let row: @MainActor @Sendable () -> Row

    /// Everyone leaves their seat, also after a test that throws.
    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else {
            try await function()
            return
        }
        try await row().sit()
        do {
            try await function()
        } catch {
            await row().leave()
            throw error
        }
        await row().leave()
    }
}

extension Trait where Self == VideoSeats {
    static var fewVideosAtOnce: Self { Self { .short } }
    static var fewTroubledVideosAtOnce: Self { Self { .troubled } }
}
