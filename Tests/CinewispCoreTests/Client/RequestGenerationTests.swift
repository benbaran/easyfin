@testable import CinewispCore
import Testing

@Suite(.serialized)
struct RequestGenerationTests {
    @Test
    func ignoresResultsFromSupersededRequests() {
        var generation = RequestGeneration()
        let first = generation.begin()

        let second = generation.begin()

        #expect(generation.isCurrent(first) == false)
        #expect(generation.isCurrent(second))
    }

    @Test
    func acceptsOnlyTheLatestProfileLoad() {
        var generation = RequestGeneration()

        let firstProfileLoad = generation.begin()
        let switchedProfileLoad = generation.begin()

        #expect(generation.isCurrent(firstProfileLoad) == false)
        #expect(generation.isCurrent(switchedProfileLoad))
    }

    @Test
    func playbackPreparationIgnoresSupersededResults() {
        var generation = PlaybackPreparationGeneration()
        let first = generation.begin()
        let second = generation.begin()

        #expect(generation.isCurrent(first) == false)
        #expect(generation.isCurrent(second))
    }
}
