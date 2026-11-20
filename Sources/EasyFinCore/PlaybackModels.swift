import Foundation

public struct PlaybackPlan: Equatable, Sendable {
    public let itemID: String
    public let url: URL
    public let mediaSourceID: String?
    public let playSessionID: String?
    public let playMethod: String
    public let startTimeTicks: Int64

    public init(
        itemID: String,
        url: URL,
        mediaSourceID: String?,
        playSessionID: String?,
        playMethod: String,
        startTimeTicks: Int64
    ) {
        self.itemID = itemID
        self.url = url
        self.mediaSourceID = mediaSourceID
        self.playSessionID = playSessionID
        self.playMethod = playMethod
        self.startTimeTicks = startTimeTicks
    }
}

struct PlaybackInfoResponse: Decodable {
    let mediaSources: [MediaSourceInfo]
    let playSessionId: String?
    let errorCode: String?

    enum CodingKeys: String, CodingKey {
        case mediaSources = "MediaSources"
        case playSessionId = "PlaySessionId"
        case errorCode = "ErrorCode"
    }
}

struct MediaSourceInfo: Decodable {
    let id: String?
    let container: String?
    let supportsDirectPlay: Bool?
    let supportsDirectStream: Bool?
    let supportsTranscoding: Bool?
    let transcodingUrl: String?
    let defaultAudioStreamIndex: Int?
    let defaultSubtitleStreamIndex: Int?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case container = "Container"
        case supportsDirectPlay = "SupportsDirectPlay"
        case supportsDirectStream = "SupportsDirectStream"
        case supportsTranscoding = "SupportsTranscoding"
        case transcodingUrl = "TranscodingUrl"
        case defaultAudioStreamIndex = "DefaultAudioStreamIndex"
        case defaultSubtitleStreamIndex = "DefaultSubtitleStreamIndex"
    }
}

struct PlaybackInfoRequest: Encodable {
    let userID: String
    let startTimeTicks: Int64
    let maxStreamingBitrate: Int
    let maxAudioChannels: Int
    let deviceProfile: DeviceProfile
    let enableDirectPlay = true
    let enableDirectStream = true
    let enableTranscoding = true
    let allowVideoStreamCopy = true
    let allowAudioStreamCopy = true
    let alwaysBurnInSubtitleWhenTranscoding = false

    enum CodingKeys: String, CodingKey {
        case userID = "UserId"
        case startTimeTicks = "StartTimeTicks"
        case maxStreamingBitrate = "MaxStreamingBitrate"
        case maxAudioChannels = "MaxAudioChannels"
        case deviceProfile = "DeviceProfile"
        case enableDirectPlay = "EnableDirectPlay"
        case enableDirectStream = "EnableDirectStream"
        case enableTranscoding = "EnableTranscoding"
        case allowVideoStreamCopy = "AllowVideoStreamCopy"
        case allowAudioStreamCopy = "AllowAudioStreamCopy"
        case alwaysBurnInSubtitleWhenTranscoding = "AlwaysBurnInSubtitleWhenTranscoding"
    }
}

struct DeviceProfile: Encodable {
    let name = "Apple AVPlayer"
    let maxStreamingBitrate = 120_000_000
    let maxStaticBitrate = 140_000_000
    let directPlayProfiles = [
        DirectPlayProfile(type: "Video", videoCodec: "h264,hevc", audioCodec: "aac,ac3,eac3,mp3", container: "mp4,m4v,mov")
    ]
    let transcodingProfiles = [
        TranscodingProfile(
            type: "Video",
            context: "Streaming",
            protocolName: "hls",
            container: "ts",
            videoCodec: "h264",
            audioCodec: "aac",
            copyTimestamps: true,
            enableSubtitlesInManifest: true
        )
    ]
    let subtitleProfiles = [
        SubtitleProfile(format: "vtt", method: "External"),
        SubtitleProfile(format: "srt", method: "External"),
        SubtitleProfile(format: "subrip", method: "External")
    ]

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case maxStreamingBitrate = "MaxStreamingBitrate"
        case maxStaticBitrate = "MaxStaticBitrate"
        case directPlayProfiles = "DirectPlayProfiles"
        case transcodingProfiles = "TranscodingProfiles"
        case subtitleProfiles = "SubtitleProfiles"
    }
}

struct DirectPlayProfile: Encodable {
    let type: String
    let videoCodec: String
    let audioCodec: String
    let container: String

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case videoCodec = "VideoCodec"
        case audioCodec = "AudioCodec"
        case container = "Container"
    }
}

struct TranscodingProfile: Encodable {
    let type: String
    let context: String
    let protocolName: String
    let container: String
    let videoCodec: String
    let audioCodec: String
    let copyTimestamps: Bool
    let enableSubtitlesInManifest: Bool

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case context = "Context"
        case protocolName = "Protocol"
        case container = "Container"
        case videoCodec = "VideoCodec"
        case audioCodec = "AudioCodec"
        case copyTimestamps = "CopyTimestamps"
        case enableSubtitlesInManifest = "EnableSubtitlesInManifest"
    }
}

struct SubtitleProfile: Encodable {
    let format: String
    let method: String

    enum CodingKeys: String, CodingKey {
        case format = "Format"
        case method = "Method"
    }
}

struct PlaybackStateInfo: Encodable {
    let itemID: String
    let mediaSourceID: String?
    let playSessionID: String?
    let playMethod: String
    let positionTicks: Int64
    let isPaused: Bool?
    let canSeek = true

    enum CodingKeys: String, CodingKey {
        case itemID = "ItemId"
        case mediaSourceID = "MediaSourceId"
        case playSessionID = "PlaySessionId"
        case playMethod = "PlayMethod"
        case positionTicks = "PositionTicks"
        case isPaused = "IsPaused"
        case canSeek = "CanSeek"
    }

}

struct PlaybackStopRequest: Encodable {
    let itemID: String
    let mediaSourceID: String?
    let playSessionID: String?
    let positionTicks: Int64
    let failed: Bool

    enum CodingKeys: String, CodingKey {
        case itemID = "ItemId"
        case mediaSourceID = "MediaSourceId"
        case playSessionID = "PlaySessionId"
        case positionTicks = "PositionTicks"
        case failed = "Failed"
    }
}
