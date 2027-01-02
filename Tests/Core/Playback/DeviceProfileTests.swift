@testable import CinewispCore
import Foundation
import Testing

struct DeviceProfileTests {
    @Test
    func asksForAV1OnlyWhereTheDeviceShowsIt() throws {
        let without = try Sent(DeviceProfile(screen: DeviceScreen(showsAV1: false)))
        #expect(without.directPlayProfiles[0].videoCodec == "h264,hevc")
        #expect(without.transcodingProfiles[0].videoCodec == "hevc,h264")

        let with = try Sent(DeviceProfile(screen: DeviceScreen(showsAV1: true)))
        #expect(with.directPlayProfiles[0].videoCodec == "h264,hevc,av1")
        // The server converts to the first one, which must stay quick to make.
        #expect(with.transcodingProfiles[0].videoCodec == "hevc,h264,av1")
    }

    @Test
    func keepsStreamsWithServerSubtitlesInTheOneKindTheyAreInTimeWith() throws {
        let sent = try Sent(DeviceProfile(usesServerSubtitlePlaylists: true, screen: DeviceScreen(showsAV1: true)))
        #expect(sent.transcodingProfiles[0].videoCodec == "h264")
        #expect(sent.transcodingProfiles[0].container == "ts")
    }

    @Test
    func describesThePicturesThatWouldStayBlack() throws {
        for profile in [DeviceProfile(), .downloads(inPieces: true)] {
            let sent = try Sent(profile)
            let h264 = try #require(sent.codecProfiles.first { $0.codec == "h264" })
            let kinds = try #require(h264.conditions.first { $0.property == "VideoProfile" })
            #expect(kinds.condition == "EqualsAny")
            #expect(!kinds.value.contains("high 10") && !kinds.value.contains("4:2:2"))
            #expect(kinds.value.components(separatedBy: "|").contains("high"))

            let hevc = try #require(sent.codecProfiles.first { $0.codec == "hevc" && $0.container == nil })
            #expect(hevc.conditions.first { $0.property == "VideoProfile" }?.value == "main|main 10")

            // Only files have this label. A stream gets the right one from the server.
            let label = try #require(sent.codecProfiles.first { $0.container == "mp4,m4v,mov" })
            #expect(label.codec == "hevc")
            #expect(label.conditions.map(\.value) == ["hvc1|dvh1"])

            for conditions in [h264.conditions, hevc.conditions] {
                #expect(conditions.contains { $0.property == "IsInterlaced" && $0.condition == "NotEquals" && $0.value == "true" })
            }
        }
    }

    /// Apple's player finds no sound in an MP4 video with MP3, and plays it silently.
    @Test
    func neverTakesAVideoWithMP3AsItIs() throws {
        for profile in [DeviceProfile(), .downloads(inPieces: true), .downloads(inPieces: false)] {
            let sent = try Sent(profile)
            #expect(sent.directPlayProfiles[0].audioCodec == "aac,ac3,eac3,alac,flac")
            // Songs are files of their own, where MP3 is fine.
            #expect(sent.directPlayProfiles[1].audioCodec?.contains("mp3") == true)
        }
    }

    @Test
    func neverConvertsAVideoJustBecauseTheServerKnowsTooLittleAboutIt() throws {
        let sent = try Sent(DeviceProfile(screen: DeviceScreen(showsAV1: true, showsDolbyVision: false)))
        #expect(sent.codecProfiles.flatMap(\.conditions).allSatisfy { !$0.isRequired })
        #expect(sent.codecProfiles.allSatisfy { $0.type == "Video" })
    }

    @Test
    func avoidsDolbyVisionWithoutAnOrdinaryPictureWhereItLooksWrong() throws {
        func refusesDolbyVision(_ screen: DeviceScreen) throws -> Bool {
            try Sent(DeviceProfile(screen: screen)).codecProfiles.flatMap(\.conditions).contains {
                $0.property == "VideoRangeType" && $0.condition == "NotEquals" && $0.value == "DOVI"
            }
        }
        #expect(try refusesDolbyVision(DeviceScreen(showsDolbyVision: false)))
        #expect(try !refusesDolbyVision(DeviceScreen(showsDolbyVision: true)))
    }
}

/// The profile as the server reads it.
private struct Sent: Decodable {
    struct Playable: Decodable {
        let videoCodec: String?
        let audioCodec: String?
        let container: String
    }

    struct Codec: Decodable {
        let type: String
        let codec: String
        let container: String?
        let conditions: [Condition]
    }

    struct Condition: Decodable {
        let property: String
        let condition: String
        let value: String
        let isRequired: Bool
    }

    let directPlayProfiles: [Playable]
    let transcodingProfiles: [Playable]
    let codecProfiles: [Codec]

    init(_ profile: DeviceProfile) throws {
        let decoder = JSONDecoder()
        // "VideoCodec" fills videoCodec.
        decoder.keyDecodingStrategy = .custom { path in
            let name = path[path.count - 1].stringValue
            return Name(stringValue: name.prefix(1).lowercased() + name.dropFirst())
        }
        self = try decoder.decode(Sent.self, from: JSONEncoder().encode(profile))
    }
}

private struct Name: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }
}
