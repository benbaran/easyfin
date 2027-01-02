@testable import Cinewisp
import Testing

final class PlaybackRecoveryTests {
    private var recovery = PlaybackRecovery()

    @Test
    func aLostConnectionIsTriedTwiceAndConvertsTheSecondTime() {
        #expect(next(after: nil, in: .init()) == .openAgain(afterAWhile: false))
        #expect(!recovery.convertsVideo)
        #expect(next(after: nil, in: .init()) == .openAgain(afterAWhile: true))
        #expect(recovery.convertsVideo)
        #expect(next(after: nil, in: .init()) == .explain)
    }

    @Test
    func aFileThatCannotPlayIsConvertedAtOnceAndOnlyOnce() {
        #expect(next(after: .unreadable, in: .init(correctsSubtitles: true)) == .openAgain(afterAWhile: false))
        #expect(recovery.convertsVideo)
        #expect(recovery.usesServerSubtitlePlaylists)
        #expect(next(after: .conversionFailed, in: .init(isConverted: true)) == .explain)
    }

    @Test
    func aSongIsNeverConverted() {
        #expect(next(after: .unreadable, in: .init(isMusic: true)) == .openAgain(afterAWhile: false))
        #expect(next(after: .unreadable, in: .init(isMusic: true)) == .openAgain(afterAWhile: true))
        #expect(!recovery.convertsVideo)
    }

    /// Nothing that the app does here changes what a TV accepts.
    @Test
    func aTVThatRefusesIsExplainedAtOnce() {
        #expect(next(after: .otherScreen, in: .init()) == .explain)
        #expect(recovery.attempts == 0)
    }

    @Test
    func aStuckVideoIsConvertedTheSecondTime() {
        #expect(nextWhenStuck(isLibraryAnswering: true))
        #expect(!recovery.convertsVideo)
        #expect(nextWhenStuck(isLibraryAnswering: true))
        #expect(recovery.convertsVideo)
        #expect(!nextWhenStuck(isLibraryAnswering: true))
    }

    @Test
    func nothingIsConvertedWhileTheLibraryDoesNotAnswer() {
        #expect(nextWhenStuck(isLibraryAnswering: false))
        #expect(nextWhenStuck(isLibraryAnswering: false))
        #expect(!recovery.convertsVideo)
    }

    @Test
    func theLibraryIsSearchedOnceAfterALostConnection() {
        _ = next(after: .unreadable, in: .init())
        #expect(!searchesForLibrary())
        recovery.startOver()
        _ = next(after: nil, in: .init())
        #expect(searchesForLibrary())
        #expect(!searchesForLibrary())
    }

    @Test
    func aVideoThatGoesOnDeservesNewTries() {
        recovery.brokeOff(at: 100)
        _ = next(after: nil, in: .init())
        recovery.played(to: 105)
        #expect(recovery.attempts == 1)
        recovery.played(to: 111)
        #expect(recovery.attempts == 0)
    }

    @Test
    func anEarlyEndIsOnlyBelievedNearTheEndAndTheSecondTime() {
        #expect(!recovery.isRestMissing(at: 99, of: 100))
        #expect(recovery.isRestMissing(at: 50, of: 100))
        #expect(recovery.isRestMissing(at: 92, of: 100))
        recovery.brokeOff(at: 92)
        _ = next(after: .partMissing, in: .init())
        #expect(!recovery.isRestMissing(at: 92, of: 100))
        #expect(recovery.isRestMissing(at: 50, of: 100))
    }

    @Test
    func aSilentFileGetsNewSoundOnceAndKeepsItsPicture() {
        #expect(hearsNothing())
        #expect(recovery.conversion == .sound)
        #expect(!recovery.convertsVideo)
        #expect(!hearsNothing())
        // If that doesn't play either, everything is made new.
        #expect(next(after: .unreadable, in: .init()) == .openAgain(afterAWhile: false))
        #expect(recovery.conversion == .everything)
        #expect(!hearsNothing())
    }

    private func hearsNothing() -> Bool { recovery.nextWhenSilent() }

    private func next(after problem: PlaybackProblem?, in situation: PlaybackRecovery.Situation) -> PlaybackRecovery.Step {
        recovery.next(after: problem, in: situation)
    }

    private func nextWhenStuck(isLibraryAnswering: Bool) -> Bool {
        recovery.nextWhenStuck(isMusic: false, isLibraryAnswering: isLibraryAnswering)
    }

    private func searchesForLibrary() -> Bool { recovery.takeServerSearch() }
}
