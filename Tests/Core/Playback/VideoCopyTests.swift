@testable import CinewispCore
import Foundation
import Testing

struct VideoCopyTests {
    private static let hour: Int64 = 36_000_000_000

    @Test
    func namesCopiesInPlainWords() throws {
        let item = try title(copies: [
            copy("small", "480p", megabytes: 700, width: 854, height: 480),
            copy("cut", "Extended Cut", megabytes: 9_000, width: 1_920, height: 1_080, ticks: Self.hour * 2),
            copy("movie", "2160p", megabytes: 24_000, width: 3_840, height: 2_160),
            copy("middle", "1080p", megabytes: 6_000, width: 1_920, height: 1_080, ticks: Self.hour + 100_000_000)
        ])
        let choices = VideoCopy.choices(for: item)
        #expect(choices.map(\.id) == ["movie", "middle", "small", "cut"])
        #expect(choices.map { $0.title.components(separatedBy: " · ")[0] }
            == ["Best Picture", "Good Picture", "Smaller", "Extended Cut"])
        #expect(choices[0].title.hasSuffix("24 GB"))
    }

    @Test
    func offersNothingWhenThereIsNothingToChoose() throws {
        #expect(VideoCopy.choices(for: try title(copies: [copy("movie", "1080p")])).isEmpty)
        #expect(VideoCopy.choices(for: try title(copies: [])).isEmpty)

        let cuts = try title(copies: [copy("movie", "Movie"), copy("cut", "Extended Cut", ticks: Self.hour * 2)])
        #expect(VideoCopy.choices(for: cuts).map { $0.title.components(separatedBy: " · ")[0] } == ["Standard", "Extended Cut"])
    }

    @Test
    func playsTheBestPictureThatNeedsNoConversion() throws {
        // A large file that only has to be repackaged beats a small one that plays as it is.
        let repackaged = copy("large", height: 1_080, reasons: "ContainerNotSupported,AudioCodecNotSupported")
        #expect(try playing([copy("small", height: 480, plays: true), repackaged]) == "large")

        // One the device can't show would make the server work hard and start late.
        let converted = copy("huge", height: 2_160, reasons: "VideoCodecNotSupported")
        #expect(try playing([converted, copy("small", height: 480, plays: true), repackaged]) == "large")
        #expect(try playing([converted, copy("medium", height: 1_080, reasons: "ContainerBitrateExceedsLimit")]) == "medium")

        // Another label for the same picture is only corrected.
        let relabeled = copy("label", height: 2_160, reasons: "VideoCodecTagNotSupported")
        #expect(try playing([relabeled, repackaged]) == "label")

        // The same picture is simplest as the original file.
        #expect(try playing([repackaged, copy("ready", height: 1_080, plays: true)]) == "ready")
    }

    @Test
    func playsAnotherCutOnlyWhenSomeonePicksIt() throws {
        let sources = [
            copy("movie", height: 1_080, reasons: "VideoCodecNotSupported"),
            copy("cut", height: 2_160, ticks: Self.hour * 2, plays: true)
        ]
        #expect(try playing(sources) == "movie")
        #expect(try playing(sources, preferred: "cut") == "cut")
        #expect(try playing(sources, preferred: "deleted") == "movie")
    }

    @Test
    func remembersThePickedCopyForEachPerson() throws {
        let name = "VideoCopyTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = VideoCopyStore(defaults: defaults)
        store.choose("small", for: "movie", userID: "ana")
        store.choose("large", for: "movie", userID: "ben")
        store.choose("cut", for: "movie", userID: "ana")
        #expect(store.copyID(for: "movie", userID: "ana") == "cut")
        #expect(store.copyID(for: "movie", userID: "ben") == "large")

        store.choose(nil, for: "movie", userID: "ana")
        #expect(store.copyID(for: "movie", userID: "ana") == nil)

        for number in 0..<200 {
            store.choose("copy", for: "title-\(number)", userID: "ana")
        }
        #expect(store.copyID(for: "movie", userID: "ben") == nil)
        #expect(store.copyID(for: "title-0", userID: "ana") == "copy")
    }

    private func playing(_ sources: [[String: Any]], preferred: String? = nil) throws -> String? {
        let data = try JSONSerialization.data(withJSONObject: ["MediaSources": sources])
        return try JSONDecoder().decode(PlaybackInfoResponse.self, from: data)
            .source(for: "movie", preferredID: preferred)?.id
    }

    private func title(copies: [[String: Any]]) throws -> JellyfinItem {
        let data = try JSONSerialization.data(withJSONObject: [
            "Id": "movie", "Name": "Movie", "Type": "Movie", "MediaSources": copies
        ] as [String: Any])
        return try JSONDecoder().decode(JellyfinItem.self, from: data)
    }

    @Test(arguments: [("Hls", false), ("External", false), ("Encode", true)])
    func onlySubtitlesDrawnOnThePictureNeedANewOne(method: String, needsConversion: Bool) throws {
        let json = """
        {"Id":"a","SupportsTranscoding":true,"TranscodingUrl":"/master.m3u8?SubtitleMethod=\(method)&TranscodeReasons=SubtitleCodecNotSupported"}
        """
        let source = try JSONDecoder().decode(MediaSourceInfo.self, from: Data(json.utf8))
        #expect(source.needsVideoConversion == needsConversion)
    }

    private func copy(
        _ id: String,
        _ name: String = "Copy",
        megabytes: Int = 1_000,
        width: Int = 1_920,
        height: Int = 1_080,
        ticks: Int64 = hour,
        plays: Bool = false,
        reasons: String? = nil
    ) -> [String: Any] {
        var copy: [String: Any] = [
            "Id": id, "Name": name, "Size": megabytes * 1_000_000, "RunTimeTicks": ticks,
            "SupportsDirectPlay": plays, "SupportsTranscoding": true,
            "MediaStreams": [["Type": "Audio", "Index": 1], ["Type": "Video", "Index": 0, "Width": width, "Height": height]]
        ]
        if let reasons {
            copy["TranscodingUrl"] = "/videos/\(id)/master.m3u8?VideoCodec=h264&TranscodeReasons=\(reasons)"
        }
        return copy
    }
}
