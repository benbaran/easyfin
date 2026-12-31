@testable import CinewispCore
import Foundation
import Testing

struct DownloadsTests {
    private let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))

    @Test
    func theListAndTheFilesSurviveClosingTheApp() throws {
        var record = DownloadRecord(item: Self.movie, userID: "ana")
        #expect(record.progress == nil)
        record.expectedBytes = 100
        record.receivedBytes = 40
        #expect(record.progress == 0.4)
        // An estimate that was too low.
        record.receivedBytes = 200
        #expect(record.progress == 0.99)
        record.state = .finished
        #expect(record.progress == 1)
        #expect(try store.load().isEmpty)
        store.save([record])
        #expect(try DownloadStore(root: store.root).load() == [record])

        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("video".utf8).write(to: file)
        try store.keep(file, for: record.id)
        #expect(store.hasVideo(for: record.id))
        #expect(store.videoSize(for: record.id) == 5)
        store.write(Data("text".utf8), to: store.subtitlesURL(for: record.id, index: 2))
        store.remove(record.id)
        store.remove(record.id)
        #expect(!store.hasVideo(for: record.id))
        #expect(!FileManager.default.fileExists(atPath: store.subtitlesURL(for: record.id, index: 2).path))
    }

    @Test
    func aListThatCannotBeReadIsNotMistakenForAnEmptyOne() throws {
        let record = DownloadRecord(item: Self.movie, userID: "ana")
        store.save([record])
        let list = store.root.appending(path: "downloads.json")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: list.path)
        #expect(throws: (any Error).self) { try store.load() }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: list.path)
        #expect(try store.load() == [record])

        // One damaged entry doesn't take the others with it.
        let entry = try #require(String(bytes: try JSONEncoder().encode(record), encoding: .utf8))
        try Data(#"[{"id":"damaged"},\#(entry)]"#.utf8).write(to: list)
        #expect(try store.load() == [record])

        store.write(Data("video".utf8), to: store.videoURL(for: record.id))
        store.write(Data("video".utf8), to: store.videoURL(for: "damaged"))
        store.removeStrays(keeping: [record.id])
        #expect(store.hasVideo(for: record.id))
        #expect(!store.hasVideo(for: "damaged"))
        #expect(try store.load() == [record])
    }

    @Test
    func stoppingNearTheEndCountsAsWatched() {
        var record = DownloadRecord(item: Self.movie, userID: "ana")
        record.stop(at: 1_800)
        #expect(record.item.userData?.playbackPositionTicks == 18_000_000_000)
        #expect(record.item.userData?.played == false)
        record.stop(at: 3_500)
        #expect(record.item.userData?.playbackPositionTicks == 0)
        #expect(record.item.userData?.played == true)
        // Starting it again doesn't make it unwatched.
        record.stop(at: 60)
        #expect(record.item.userData?.played == true)
    }

    @Test
    func repackagedPicturesGetTheLabelAppleNeeds() throws {
        let entry = Self.box("hev1", Data(count: 8))
        let formats = Self.box("stsd", Data([0, 0, 0, 0, 0, 0, 0, 1]) + entry)
        // The same letters outside the list of formats are somebody's data.
        let file = Self.box("ftyp", Data("isom".utf8)) + Self.box("moov", Self.box("trak", formats)) + Self.box("mdat", Data("hev1".utf8))
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try file.write(to: url)
        try MovieFile.useApplePictureLabel(in: url)
        let changed = try Data(contentsOf: url)
        #expect(changed.count == file.count)
        #expect(changed.range(of: Data("hvc1".utf8)) != nil)
        #expect(changed.suffix(4) == Data("hev1".utf8))

        try Data("not a video".utf8).write(to: url)
        try MovieFile.useApplePictureLabel(in: url)
        #expect(try Data(contentsOf: url) == Data("not a video".utf8))
    }

    @Test
    func subtitlesShowAtTheirMoment() {
        let cues = SubtitleCues("""
        WEBVTT

        1
        00:01.000 --> 00:03.000 line:90%
        <i>Tom &amp; Ana</i>
        {\\an8}second line

        01:00:02,000 --> 01:00:04,000
        Later

        00:02.500 --> 00:04.000
        Me too

        00:09.000 --> 00:08.000
        Never
        """)
        #expect(cues.text(at: 0.5) == nil)
        #expect(cues.text(at: 1) == "Tom & Ana\nsecond line")
        #expect(cues.text(at: 2.7) == "Tom & Ana\nsecond line\nMe too")
        #expect(cues.text(at: 3.5) == "Me too")
        #expect(cues.text(at: 3_603) == "Later")
        #expect(cues.text(at: 8.5) == nil)
    }

    @Test
    func onlyTheLastPlaceIsSentForEachVideo() {
        let progress = OfflineProgressStore(defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard)
        let first = OfflineProgress(itemID: "movie", userID: "ana", positionTicks: 1, isPlayed: false)
        let last = OfflineProgress(itemID: "movie", userID: "ana", positionTicks: 2, isPlayed: false)
        progress.add(first)
        progress.add(last)
        progress.add(OfflineProgress(itemID: "movie", userID: "ben", positionTicks: 3, isPlayed: true))
        #expect(progress.pending(for: "ana") == [last])
        progress.remove(first)
        #expect(progress.pending(for: "ana") == [last])
        progress.remove(last)
        #expect(progress.pending(for: "ana").isEmpty)
        #expect(progress.pending(for: "ben").count == 1)
    }

    private static let movie = JellyfinItem(
        id: "movie", name: "Movie", type: "Movie", overview: nil, productionYear: nil, runTimeTicks: 36_000_000_000,
        imageTags: nil, backdropImageTags: nil, userData: nil
    )

    private static func box(_ name: String, _ contents: Data) -> Data {
        let size = UInt32(contents.count + 8)
        return Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: size >> $0) }) + Data(name.utf8) + contents
    }
}
