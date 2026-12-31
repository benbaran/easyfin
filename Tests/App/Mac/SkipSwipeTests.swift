#if os(macOS)
@testable import Cinewisp
import Testing

struct SkipSwipeTests {
    @Test
    func movingTheFingersSidewaysMovesThroughTheVideo() {
        var swipe = SkipSwipe(from: 60, duration: 600)
        swipe.move(x: 50, y: 4)
        swipe.move(x: 50, y: -2)
        #expect(swipe.seconds == 70)
        swipe.move(x: -300, y: 0)
        #expect(swipe.seconds == 40)
    }

    @Test
    func aSwipeNeverLeavesTheVideo() {
        var swipe = SkipSwipe(from: 60, duration: 100)
        swipe.move(x: 5_000, y: 0)
        #expect(swipe.seconds == 100)
        swipe.move(x: -50_000, y: 0)
        #expect(swipe.seconds == 0)
    }

    @Test
    func restingFingersAndSwipesUpOrDownDoNothing() {
        var resting = SkipSwipe(from: 60, duration: 600)
        resting.move(x: 6, y: 1)
        #expect(resting.seconds == nil)

        var upward = SkipSwipe(from: 60, duration: 600)
        upward.move(x: 10, y: 40)
        // It began upward, so it can't turn into a skip.
        upward.move(x: 400, y: 0)
        #expect(upward.seconds == nil)
    }

    @Test
    func aVideoOfUnknownLengthStaysWhereItIs() {
        var swipe = SkipSwipe(from: 0, duration: 0)
        swipe.move(x: 100, y: 0)
        #expect(swipe.seconds == nil)
    }
}
#endif
