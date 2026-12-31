@testable import Cinewisp
@testable import CinewispCore
import Foundation

final class MemoryCredentials: CredentialDataStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    private var isUnavailable = false

    /// Like a device that hasn't been unlocked since it started.
    var isLocked: Bool {
        get { lock.withLock { isUnavailable } }
        set { lock.withLock { isUnavailable = newValue } }
    }

    func load() throws -> Data? {
        guard !isLocked else { throw CredentialStoreError.keychain(errSecInteractionNotAllowed) }
        return lock.withLock { data }
    }
    func save(_ data: Data) throws { lock.withLock { self.data = data } }
    func delete() throws { lock.withLock { data = nil } }
}

/// Waits for work the app starts in the background, such as telling the server about a sign-out.
/// GitHub's machines can take several seconds over what is instant elsewhere, so this allows at least ten.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    // Only a test that fails takes this long. GitHub's simulators can stall for many seconds.
    for _ in 0..<3_000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// Whether something holds all along. Nothing announces what never happens, so this can only look for a while.
@MainActor
func stays(for duration: Duration, _ condition: () -> Bool) async -> Bool {
    let end = ContinuousClock.now + duration
    repeat {
        guard condition() else { return false }
        try? await Task.sleep(for: .milliseconds(10))
    } while ContinuousClock.now < end
    return condition()
}
