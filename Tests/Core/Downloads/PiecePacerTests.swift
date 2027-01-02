@testable import CinewispCore
import Foundation
import Testing

final class PiecePacerTests {
    private var pacer = PiecePacer()
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test
    func aFewAreOnTheirWayAndEachArrivalMakesRoomForAnother() throws {
        try add("film", missing: [0, 1, 2, 3, 4])
        #expect(next() == [0, 1, 2])
        #expect(next().isEmpty)
        arrived(1, after: 1)
        #expect(next() == [3])
        // The same one may arrive twice.
        arrived(1, after: 1)
        #expect(next().isEmpty)
    }

    @Test
    func theNextVideoWaitsUntilTheFirstIsDone() throws {
        try add("film", missing: [0, 1])
        try add("other", missing: [5, 6])
        #expect(next() == [0, 1])
        arrived(0, after: 1)
        #expect(next().isEmpty)
        arrived(1, after: 2)
        #expect(next() == [5, 6])
    }

    @Test
    func aSleepingAppLeavesATimeForEachThatFollowsHowQuicklyTheyArrived() throws {
        try add("film", missing: Array(0..<10))
        _ = next()
        for index in 0..<5 {
            arrived(index, after: Double(index) * 2)
            _ = next()
        }
        // 5, 6, and 7 are on their way.
        let schedule = schedule()
        #expect(schedule.map(\.piece.index) == [8, 9])
        #expect(schedule.map { $0.date.timeIntervalSince(start) } == [2.5, 5])
        #expect(next().isEmpty)
    }

    /// Six seconds of film arrive every three, until the library shows what it can do.
    @Test
    func withoutExperienceItAsksForTwiceTheSpeedOfTheFilm() throws {
        try add("film", missing: [1, 2])
        try add("other", missing: [1])
        let schedule = schedule()
        #expect(schedule.map(\.piece.id) == ["film", "film", "other"])
        #expect(schedule.map { $0.date.timeIntervalSince(start) } == [3, 6, 9])
    }

    @Test
    func anOpenAppGoesOnWithWhatWasLeftInOrder() throws {
        try add("film", missing: [0, 1, 2, 3, 4, 5])
        _ = next()
        _ = schedule()
        arrived(0, after: 1)
        arrived(3, after: 2)
        takeBack([5, 4])
        // 1 and 2 are still on their way.
        #expect(next() == [4])
        arrived(1, after: 3)
        #expect(next() == [5])
    }

    @Test
    func aRemovedVideoMakesRoom() throws {
        try add("film", missing: [0, 1])
        try add("other", missing: [7])
        _ = next()
        remove("film")
        #expect(next() == [7])
        arrived(0, after: 1)
        #expect(next().isEmpty)
    }

    // MARK: Helpers

    private func add(_ id: String, missing: [Int]) throws {
        let list = "#EXTM3U\n#EXT-X-MAP:URI=\"start.mp4\"\n" + (0..<10).map { "#EXTINF:6,\n\($0).mp4\n" }.joined() + "#EXT-X-ENDLIST"
        let address = try #require(URL(string: "https://library.test/main.m3u8"))
        pacer.add(id, missing: missing, of: try #require(DownloadPieces(list: list, at: address, recipe: id)))
    }

    private func next() -> [Int] { pacer.next().map(\.index) }

    private func arrived(_ index: Int, after seconds: Double) {
        pacer.arrived(.init(id: "film", index: index), at: start + seconds)
    }

    private func schedule() -> [(piece: PiecePacer.Piece, date: Date)] { pacer.schedule(from: start) }
    private func takeBack(_ indexes: [Int]) { pacer.takeBack(indexes.map { .init(id: "film", index: $0) }) }
    private func remove(_ id: String) { pacer.remove(id) }
}
