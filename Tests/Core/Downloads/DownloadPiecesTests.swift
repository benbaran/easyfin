@testable import CinewispCore
import Foundation
import Testing

struct DownloadPiecesTests {
    private let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))

    // MARK: The list

    private static let list = """
    #EXTM3U
    #EXT-X-VERSION:7
    #EXT-X-MAP:URI="hls1/main/-1.mp4?PlaySessionId=play"
    #EXTINF:6.0, nodesc
    hls1/main/0.mp4?PlaySessionId=play
    #EXTINF:3.5, nodesc
    hls1/main/1.mp4?PlaySessionId=play
    #EXT-X-ENDLIST
    """

    /// Otherwise the system would ask for a hundred pieces at once, far ahead of what the library has converted.
    @Test(arguments: [("http/1.1", true), ("h2", false), ("h3", false), (nil, true)])
    func onlyComeOverConnectionsThatCarryOneAtATime(connection: String?, isInOrder: Bool) {
        #expect(DownloadPieces.arriveInOrder(over: connection) == isInOrder)
    }

    @Test
    func readsTheBeginningAndEveryPiece() throws {
        let address = try #require(URL(string: "http://library.test/videos/film/main.m3u8?ApiKey=secret"))
        let pieces = try #require(DownloadPieces(list: Self.list, at: address, recipe: "film"))
        #expect(pieces.addresses.map(\.absoluteString) == [-1, 0, 1].map {
            "http://library.test/videos/film/hls1/main/\($0).mp4?PlaySessionId=play"
        })
        #expect(pieces.seconds == [0, 6, 3.5])
    }

    /// Without the end, pieces would be missing. Without a beginning, they don't make a file.
    @Test(arguments: ["#EXT-X-ENDLIST", #"#EXT-X-MAP:URI="hls1/main/-1.mp4?PlaySessionId=play""#, "#EXTINF:3.5, nodesc"])
    func refusesAListThatIsNotComplete(line: String) throws {
        let address = try #require(URL(string: "http://library.test/main.m3u8"))
        #expect(DownloadPieces(list: Self.list.replacing(line, with: ""), at: address, recipe: "film") == nil)
        #expect(DownloadPieces(list: "<html>Not found</html>", at: address, recipe: "film") == nil)
    }

    @Test
    func aRecipeIsTheSameOnAnotherDayButNotForAnotherQuality() throws {
        func recipe(_ query: String) throws -> String {
            DownloadPieces.recipe(of: try #require(URL(string: "http://library.test/videos/film/master.m3u8?\(query)")))
        }
        let first = try recipe("VideoBitrate=900&AudioStreamIndex=1&PlaySessionId=one&ApiKey=old")
        #expect(try recipe("AudioStreamIndex=1&VideoBitrate=900&PlaySessionId=two&ApiKey=new") == first)
        #expect(try recipe("VideoBitrate=100&AudioStreamIndex=1&PlaySessionId=one&ApiKey=old") != first)
        #expect(try recipe("VideoBitrate=900&AudioStreamIndex=2&PlaySessionId=one&ApiKey=old") != first)
        #expect(!first.contains("old"))
    }

    // MARK: Joining

    @Test
    func joinsPiecesInOrderHoweverTheyArriveAndCountsOn() throws {
        #expect(try store.begin(pieces(4), attempt: "a", for: "film") == [0, 1, 2, 3])
        #expect(try keep(2, "a")?.isComplete == false)
        #expect(try keep(0, "a")?.share == 1.0 / 3)
        #expect(try keep(1, "a")?.share == 2.0 / 3)
        #expect(!store.hasVideo(for: "film"))
        #expect(try keep(3, "a")?.isComplete == true)
        let video = try Data(contentsOf: store.videoURL(for: "film"))
        #expect(video == piece(0, 0) + piece(1, 1) + piece(2, 2) + piece(3, 3))
        #expect(store.receivedPieces(for: "film") == 0)
    }

    @Test
    func goesOnAfterAPauseWithoutWhatIsHere() throws {
        _ = try store.begin(pieces(4), attempt: "a", for: "film")
        _ = try keep(0, "a")
        _ = try keep(1, "a")
        _ = try keep(3, "a")
        // The app may have ended while it wrote the file.
        let partial = store.root.appending(path: "film/partial.mp4")
        let handle = try FileHandle(forWritingTo: partial)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("half a piece".utf8))
        try handle.close()

        let reopened = DownloadStore(root: store.root)
        #expect(reopened.receivedPieces(for: "film") == 3)
        #expect(try reopened.begin(pieces(4), attempt: "b", for: "film") == [2])
        // One that was still on its way belongs to the attempt before.
        #expect(try keep(2, "a") == nil)
        #expect(!reopened.lacksOnly([], attempt: "b", for: "film"))
        #expect(reopened.lacksOnly([2], attempt: "b", for: "film"))
        #expect(!reopened.lacksOnly([2], attempt: "a", for: "film"))
        #expect(try keep(2, "b")?.isComplete == true)
        #expect(try Data(contentsOf: store.videoURL(for: "film")) == piece(0, 0) + piece(1, 1) + piece(2, 2) + piece(3, 3))
    }

    @Test
    func anotherRecipeStartsOver() throws {
        _ = try store.begin(pieces(3), attempt: "a", for: "film")
        _ = try keep(0, "a")
        #expect(try store.begin(pieces(3, recipe: "smaller"), attempt: "b", for: "film") == [0, 1, 2])
        #expect(store.receivedPieces(for: "film") == 0)
    }

    @Test
    func neverAddsSomethingThatIsNoVideo() throws {
        _ = try store.begin(pieces(3), attempt: "a", for: "film")
        for damaged in [Data(), Data("<html>Sorry</html>".utf8), piece(0, 0).dropLast()] {
            #expect(throws: (any Error).self) { try keep(0, "a", damaged) }
        }
        #expect(store.receivedPieces(for: "film") == 0)
        #expect(try keep(0, "a") != nil)
    }

    private func pieces(_ count: Int, recipe: String = "film") throws -> DownloadPieces {
        let list = ["#EXT-X-MAP:URI=\"0\""] + (1..<count).flatMap { ["#EXTINF:5,", "\($0)"] } + ["#EXT-X-ENDLIST"]
        let address = try #require(URL(string: "http://library.test/main.m3u8"))
        return try #require(DownloadPieces(list: list.joined(separator: "\n"), at: address, recipe: recipe))
    }

    private func keep(_ index: Int, _ attempt: String, _ contents: Data? = nil) throws -> DownloadStore.PiecesReceived? {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        // The library counts from one again each time.
        try (contents ?? piece(index, 1)).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        return try store.keepPiece(file, index: index, attempt: attempt, for: "film")
    }

    /// The smallest thing with the shape of a piece. The first one has no numbered part.
    private func piece(_ index: Int, _ number: UInt8) -> Data {
        func box(_ type: String, _ content: Data) -> Data {
            Data([0, 0, 0, UInt8(8 + content.count)]) + Data(type.utf8) + content
        }
        let contents = box("mdat", Data("piece \(index)".utf8))
        guard index > 0 else { return box("ftyp", Data("isom".utf8)) + contents }
        return box("styp", Data("msdh".utf8)) + box("moof", box("mfhd", Data([0, 0, 0, 0, 0, 0, 0, number]))) + contents
    }
}
