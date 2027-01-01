@testable import CinewispCore
import Testing

struct TicksTests {
    @Test
    func turnSecondsIntoTicksAndBack() {
        #expect(Ticks.count(in: 1.5) == 15_000_000)
        #expect(Ticks.count(in: -2) == -20_000_000)
        #expect(Ticks.seconds(15_000_000) == 1.5)
        #expect(Ticks.seconds(Ticks.count(in: 5_400.25)) == 5_400.25)
    }
}
