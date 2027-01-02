@testable import CinewispCore
import Foundation
import Testing

@Suite
struct VideoPartTests {
    @Test
    func everyFileKeepsTheTitlesNameAndItsOwnLength() {
        let title = Self.item("film", minutes: 60, parts: 3)
        let parts = title.split(before: [Self.item("b", minutes: 50), Self.item("c", minutes: 40)])
        #expect(parts.map(\.id) == ["film", "b", "c"])
        #expect(parts.map(\.name) == ["Film · Part 1", "Film · Part 2", "Film · Part 3"])
        #expect(parts.map(\.duration) == ["1h 0m", "50m", "40m"])
        #expect(parts.map(\.titleID) == ["film", "film", "film"])
        #expect(parts.map { $0.part?.isLast } == [false, false, true])
        #expect(parts.allSatisfy { !$0.isSplit })
        #expect(title.split(before: []) == [title])
    }

    @Test
    func aSplitTitleNeverShowsTheLengthOfItsFirstFile() {
        var title = Self.item("film", minutes: 60, parts: 2, at: 30)
        #expect(title.isSplit)
        #expect(title.duration == nil)
        #expect(title.remainingDuration == nil)
        #expect(title.watchedFraction == 0.25)
        title.totalTicks = 110 * Self.minute
        #expect(title.duration == "1h 50m")
        #expect(title.copy(userData: UserData(playbackPositionTicks: 0, played: true)).duration == "1h 50m")
        #expect(Self.item("film", minutes: 60, parts: 1, at: 30).watchedFraction == 0.5)
    }

    @Test
    func playbackGoesOnWhereSomeoneStopped() {
        func start(_ parts: [JellyfinItem]) -> Int { JellyfinItem.partToPlay(in: parts) }
        func file(_ place: Double, _ played: Bool, _ day: Int? = nil) -> JellyfinItem {
            Self.item("part", minutes: 60, at: place, played: played, day: day)
        }
        #expect(start([file(0, false), file(0, false)]) == 0)
        #expect(start([file(20, false, 1), file(0, false)]) == 0)
        // The first part is over, and nobody began the second yet.
        #expect(start([file(59.95, false, 1), file(0, false), file(0, false)]) == 1)
        #expect(start([file(59.95, false, 1), file(20, false, 2), file(0, false)]) == 1)
        #expect(start([file(59.95, false, 1), file(0, true, 2), file(0, false)]) == 2)
        #expect(start([file(59.95, false, 1), file(0, true, 2), file(5, false, 3)]) == 2)
        // Someone who saw all of it begins again, and then goes on where they are now.
        #expect(start([file(0, true, 4), file(0, true, 2), file(0, true, 3)]) == 0)
        #expect(start([file(59.95, false, 5), file(0, true, 2), file(0, true, 3)]) == 1)
        #expect(start([file(10, false, 5), file(30, false, 2)]) == 0)
        // Another app left off in the second part, which marks the title as watched.
        #expect(start([file(0, true, 1), file(30, false, 2)]) == 1)
        #expect(JellyfinItem.partToPlay(in: []) == 0)
    }

    @Test
    func theFilesTakeTheTitlesPlaceInAQueue() {
        let film = Self.item("film", minutes: 60, parts: 2)
        let parts = film.split(before: [Self.item("b", minutes: 50)])
        let others = ["one", "two", "three"].map { Self.item($0, minutes: 10) }
        var queue = PlaybackQueue(items: [others[0], film, others[1]], startingAt: film)
        queue.split(into: parts, startingAt: 0)
        #expect(queue.items.map(\.id) == ["one", "film", "b", "two"])
        #expect(queue.nextPart?.id == "b")
        #expect(!queue.isAtEnd)
        queue.move(to: 2)
        #expect(queue.currentParts == [1, 2])
        #expect(queue.nextPart == nil)

        queue = PlaybackQueue(items: [others[0], film, others[1]], startingAt: film)
        queue.shuffle()
        queue.split(into: parts, startingAt: 1)
        #expect(queue.current.id == "b")
        queue.move(to: 0)
        // Nothing that arrives later lands between two parts.
        queue.append([others[2]])
        #expect(queue.items.prefix(2).map(\.id) == ["film", "b"])
        queue.restoreOrder()
        #expect(queue.items.map(\.id) == ["one", "film", "b", "two", "three"])
        #expect(queue.current.id == "film")
    }

    @Test
    func aPartOfADownloadSurvivesBeingSaved() throws {
        let part = Self.item("film", minutes: 60, parts: 2).split(before: [Self.item("b", minutes: 50)])[1]
        let record = try JSONDecoder().decode(
            DownloadRecord.self, from: JSONEncoder().encode(DownloadRecord(item: part, userID: "ben"))
        )
        #expect(record.item == part)
        #expect(record.item.part?.number == 2)
    }

    @Test
    func aTitleIsHereOnceAllItsFilesAre() {
        var first = DownloadRecord(item: Self.item("film", minutes: 60), userID: "ben")
        var second = DownloadRecord(item: Self.item("b", minutes: 60), userID: "ben")
        first.state = .finished
        #expect(TitleDownload([first, second])?.state == .waiting)
        second.state = .downloading
        second.expectedBytes = 100
        second.receivedBytes = 50
        #expect(TitleDownload([first, second])?.state == .downloading)
        #expect(TitleDownload([first, second])?.progress == 0.75)
        second.state = .finished
        #expect(TitleDownload([first, second])?.state == .finished)
        #expect(TitleDownload([]) == nil)
    }

    private static let minute: Int64 = 600_000_000

    private static func item(
        _ id: String, minutes: Double, parts: Int? = nil, at place: Double = 0, played: Bool = false, day: Int? = nil
    ) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id.capitalized, type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: Int64(minutes * Double(minute)), imageTags: nil, backdropImageTags: nil,
            userData: UserData(
                playbackPositionTicks: Int64(place * Double(minute)), played: played, playedPercentage: place / minutes * 100,
                lastPlayed: day.map { "2027-01-0\($0)T20:00:00Z" }
            ),
            partCount: parts
        )
    }
}
