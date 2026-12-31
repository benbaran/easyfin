import Testing

/// Lets only a few tests with a video run at once. Apple's player opens at most 32 videos at a time. With more, the
/// whole app stands still until one of them gives up, even in tests that have nothing to do with videos.
struct VideoSeats: SuiteTrait, TestTrait, TestScoping {
    let isRecursive = true

    @MainActor private static var free = 8

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else {
            try await function()
            return
        }
        try await Self.sit()
        do {
            try await function()
        } catch {
            await Self.leave()
            throw error
        }
        await Self.leave()
    }

    @MainActor
    private static func sit() async throws {
        while free < 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        free -= 1
    }

    @MainActor
    private static func leave() {
        free += 1
    }
}

extension Trait where Self == VideoSeats {
    static var fewVideosAtOnce: Self { Self() }
}
