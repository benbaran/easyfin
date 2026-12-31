@testable import CinewispCore
import Testing

@Suite
struct PlaybackQueueTests {
    private let songs = (1...6).map { PlaybackQueueTests.song("song-\($0)") }

    @Test
    func movesThroughItsItemsAndStopsAtTheEnd() {
        var queue = PlaybackQueue(items: songs, startingAt: songs[4])
        #expect(queue.current.id == "song-5")
        #expect(queue.previousIndex == 3)
        #expect(queue.nextIndex == 5)
        queue.move(to: 5)
        #expect(queue.isAtEnd)
        #expect(queue.nextIndex == nil)
        queue.move(to: 9)
        #expect(queue.index == 5)
        queue.move(to: 0)
        #expect(queue.previousIndex == nil)
    }

    @Test
    func repeatingEverythingContinuesWithTheFirstSong() {
        var queue = PlaybackQueue(items: songs, startingAt: songs[5])
        queue.repeatMode = .all
        #expect(queue.nextIndex == 0)
        queue.repeatMode = .one
        #expect(queue.nextIndex == nil)

        var single = PlaybackQueue(items: [songs[0]], startingAt: songs[0])
        single.repeatMode = .all
        #expect(single.nextIndex == nil)
        #expect(Set(RepeatMode.allCases.map(\.title)).count == RepeatMode.allCases.count)
    }

    @Test
    func shufflingKeepsTheCurrentSongAndLosesNothing() {
        var queue = PlaybackQueue(items: songs, startingAt: songs[2])
        queue.shuffle()
        #expect(queue.isShuffled)
        #expect(queue.index == 0)
        #expect(queue.current.id == "song-3")
        #expect(queue.items.map(\.id).sorted() == songs.map(\.id))

        queue.move(to: 3)
        let playing = queue.current
        // Shuffling again still remembers the first order.
        queue.shuffle()
        #expect(queue.current == playing)
        queue.restoreOrder()
        #expect(!queue.isShuffled)
        #expect(queue.items == songs)
        #expect(queue.current == playing)
        queue.restoreOrder()
        #expect(queue.items == songs)
    }

    @Test
    func aSongListedTwiceKeepsItsPlace() {
        let repeated = [songs[0], songs[1], songs[0]]
        var queue = PlaybackQueue(items: repeated, startingAt: songs[1])
        queue.move(to: 2)
        queue.shuffle()
        queue.restoreOrder()
        #expect(queue.items == repeated)
        #expect(queue.index == 2)
    }

    @Test
    func continuesWithSomethingNew() {
        var queue = PlaybackQueue(items: songs, startingAt: songs[0])
        queue.shuffle()
        queue.continueWith(Self.song("extra"))
        #expect(queue.current.id == "extra")
        queue.restoreOrder()
        #expect(queue.items.map(\.id) == songs.map(\.id) + ["extra"])
        #expect(queue.current.id == "extra")
    }

    @Test
    func songsThatArriveLaterJoinTheQueue() {
        var queue = PlaybackQueue(items: Array(songs.prefix(2)), startingAt: songs[1])
        queue.append(Array(songs.dropFirst(2)))
        #expect(queue.items == songs)
        #expect(queue.nextIndex == 2)

        var shuffled = PlaybackQueue(items: Array(songs.prefix(2)), startingAt: songs[1])
        shuffled.shuffle()
        shuffled.append(Array(songs.dropFirst(2)))
        #expect(shuffled.current == songs[1])
        #expect(Set(shuffled.items.map(\.id)) == Set(songs.map(\.id)))
        shuffled.restoreOrder()
        #expect(shuffled.items == songs)
        #expect(shuffled.current == songs[1])
    }

    private static func song(_ id: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: "Audio", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }
}
