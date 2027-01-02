import AVFoundation
import VideoToolbox

/// Which pictures this device can show. Without it, a server would send some that play as sound over a black screen.
struct DeviceScreen: Sendable {
    var showsAV1 = false
    var showsDolbyVision = true

    static let current = DeviceScreen(
        showsAV1: VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1),
        // Every Apple device that shows HDR also shows Dolby Vision.
        showsDolbyVision: AVPlayer.eligibleForHDRPlayback
    )

    var codecs: String { showsAV1 ? "h264,hevc,av1" : "h264,hevc" }

    /// The server converts to the first one, and AV1 would take it far too long.
    var streamedCodecs: String { showsAV1 ? "hevc,h264,av1" : "hevc,h264" }

    var codecProfiles: [CodecProfile] {
        // Older kinds of H.264 store lines in two halves, and newer ones more colors than Apple devices read.
        let h264 = CodecProfile(codec: "h264", conditions: [
            ProfileCondition("VideoProfile", .equalsAny, "high|main|baseline|constrained baseline|constrained high"),
            ProfileCondition("IsInterlaced", .notEquals, "true"),
            ProfileCondition("VideoLevel", .lessThanEqual, "52")
        ])
        var hevc = [
            ProfileCondition("VideoProfile", .equalsAny, "main|main 10"),
            ProfileCondition("IsInterlaced", .notEquals, "true"),
            ProfileCondition("VideoLevel", .lessThanEqual, "183")
        ]
        if !showsDolbyVision {
            // This one has no ordinary picture to fall back on, so it would look green and purple.
            hevc.append(ProfileCondition("VideoRangeType", .notEquals, "DOVI"))
        }
        return [
            h264,
            CodecProfile(codec: "hevc", conditions: hevc),
            // The same picture with another label shows as black. Sent as a stream, the server labels it correctly.
            CodecProfile(codec: "hevc", container: "mp4,m4v,mov", conditions: [
                ProfileCondition("VideoCodecTag", .equalsAny, "hvc1|dvh1")
            ])
        ]
    }
}

struct CodecProfile: Encodable {
    let type = "Video"
    let codec: String
    var container: String?
    let conditions: [ProfileCondition]

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case codec = "Codec"
        case container = "Container"
        case conditions = "Conditions"
    }
}

struct ProfileCondition: Encodable {
    enum Comparison: String, Encodable {
        case equalsAny = "EqualsAny"
        case notEquals = "NotEquals"
        case lessThanEqual = "LessThanEqual"
    }

    let property: String
    let comparison: Comparison
    let value: String
    /// Plays a video that the server knows too little about, instead of converting it to be safe.
    let isRequired = false

    init(_ property: String, _ comparison: Comparison, _ value: String) {
        self.property = property
        self.comparison = comparison
        self.value = value
    }

    enum CodingKeys: String, CodingKey {
        case property = "Property"
        case comparison = "Condition"
        case value = "Value"
        case isRequired = "IsRequired"
    }
}

struct DeviceProfile: Encodable {
    let name = "Apple AVPlayer"
    let maxStreamingBitrate = 120_000_000
    let maxStaticBitrate = 140_000_000
    let directPlayProfiles: [DirectPlayProfile]
    let codecProfiles: [CodecProfile]
    let transcodingProfiles: [TranscodingProfile]

    /// HEVC needs MP4 segments, but the server's own subtitle playlists are only in time with TS segments.
    /// - Parameter showsSubtitlesOfOriginals: Whether the app shows the words of a file that's sent as it is.
    init(usesServerSubtitlePlaylists: Bool = false, showsSubtitlesOfOriginals: Bool = false, screen: DeviceScreen = .current) {
        let transcodingProfiles = [
            TranscodingProfile(
                type: "Video",
                context: "Streaming",
                protocolName: "hls",
                container: usesServerSubtitlePlaylists ? "ts" : "mp4",
                videoCodec: usesServerSubtitlePlaylists ? "h264" : screen.streamedCodecs,
                // The first one is used when the sound must be converted. The others keep surround sound as it is.
                audioCodec: "aac,ac3,eac3",
                copyTimestamps: true,
                enableSubtitlesInManifest: true
            ),
            Self.audioTranscodingProfile
        ]
        // AVPlayer can't load separate subtitle files, so text subtitles must be part of a stream. The server takes the
        // first one that fits, and only an original has no place for the first.
        let streamed = [SubtitleProfile(format: "vtt", method: "Hls")]
        self.init(
            transcodingProfiles: transcodingProfiles,
            subtitleProfiles: showsSubtitlesOfOriginals ? streamed + [SubtitleProfile(format: "vtt", method: "External")] : streamed,
            screen: screen
        )
    }

    /// A video to keep on the device. The app shows its subtitles from files of their own.
    /// - Parameter inPieces: Whether one that must be converted comes in many short pieces instead of a single file.
    static func downloads(inPieces: Bool) -> DeviceProfile {
        DeviceProfile(
            transcodingProfiles: [
                TranscodingProfile(
                    type: "Video",
                    context: "Streaming",
                    protocolName: inPieces ? "hls" : "http",
                    container: "mp4",
                    videoCodec: DeviceScreen.current.streamedCodecs,
                    audioCodec: "aac,ac3,eac3",
                    copyTimestamps: false,
                    enableSubtitlesInManifest: false
                )
            ],
            subtitleProfiles: [SubtitleProfile(format: "vtt", method: "External")],
            screen: .current
        )
    }

    private init(transcodingProfiles: [TranscodingProfile], subtitleProfiles: [SubtitleProfile], screen: DeviceScreen) {
        directPlayProfiles = [
            // MP3 is missing because AVPlayer doesn't find it in an MP4 file, and plays the video without any sound.
            DirectPlayProfile(type: "Video", videoCodec: screen.codecs, audioCodec: "aac,ac3,eac3,alac,flac", container: "mp4,m4v,mov"),
            DirectPlayProfile(type: "Audio", videoCodec: nil, audioCodec: "aac,mp3,alac", container: "mp3,aac,m4a,mp4"),
            DirectPlayProfile(type: "Audio", videoCodec: nil, audioCodec: "flac", container: "flac")
        ]
        codecProfiles = screen.codecProfiles
        self.transcodingProfiles = transcodingProfiles
        self.subtitleProfiles = subtitleProfiles
    }

    private static let audioTranscodingProfile = TranscodingProfile(
        type: "Audio",
        context: "Streaming",
        protocolName: "http",
        container: "mp3",
        videoCodec: nil,
        audioCodec: "mp3",
        copyTimestamps: false,
        enableSubtitlesInManifest: false
    )
    let subtitleProfiles: [SubtitleProfile]

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case maxStreamingBitrate = "MaxStreamingBitrate"
        case maxStaticBitrate = "MaxStaticBitrate"
        case directPlayProfiles = "DirectPlayProfiles"
        case codecProfiles = "CodecProfiles"
        case transcodingProfiles = "TranscodingProfiles"
        case subtitleProfiles = "SubtitleProfiles"
    }
}

struct DirectPlayProfile: Encodable {
    let type: String
    let videoCodec: String?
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
    let videoCodec: String?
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
