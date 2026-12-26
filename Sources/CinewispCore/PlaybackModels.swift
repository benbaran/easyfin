import Foundation

public struct PlaybackPreparationGeneration: Sendable, Equatable {
    private var value: UInt64

    public init() {
        value = 0
    }

    public mutating func begin() -> UInt64 {
        value &+= 1
        return value
    }

    public func isCurrent(_ generation: UInt64) -> Bool {
        value == generation
    }
}

public struct PlaybackPlan: Equatable, Sendable {
    public let itemID: String
    public let url: URL
    public let mediaSourceID: String?
    public let playSessionID: String?
    public let playMethod: String
    public let startTimeTicks: Int64
    public let audioTracks: [PlaybackTrack]
    public let subtitleTracks: [PlaybackTrack]
    public let selectedAudioIndex: Int?
    public let selectedSubtitleIndex: Int?
    /// Whether the stream's subtitles are only in time once `SubtitlePlaylist` has corrected them.
    public let needsSubtitleCorrection: Bool

    public init(
        itemID: String,
        url: URL,
        mediaSourceID: String?,
        playSessionID: String?,
        playMethod: String,
        startTimeTicks: Int64,
        audioTracks: [PlaybackTrack] = [],
        subtitleTracks: [PlaybackTrack] = [],
        selectedAudioIndex: Int? = nil,
        selectedSubtitleIndex: Int? = nil,
        needsSubtitleCorrection: Bool = false
    ) {
        self.itemID = itemID
        self.url = url
        self.mediaSourceID = mediaSourceID
        self.playSessionID = playSessionID
        self.playMethod = playMethod
        self.startTimeTicks = startTimeTicks
        self.audioTracks = audioTracks
        self.subtitleTracks = subtitleTracks
        self.selectedAudioIndex = selectedAudioIndex
        self.selectedSubtitleIndex = selectedSubtitleIndex
        self.needsSubtitleCorrection = needsSubtitleCorrection
    }
}

public struct PlaybackTrack: Equatable, Hashable, Identifiable, Sendable {
    public let index: Int
    public let name: String
    public let isDefault: Bool
    /// The language code from the server, if the track has one.
    public let language: String?
    /// Whether these are subtitles made of text. Others are pictures, which the server draws into the video.
    public let isText: Bool

    public var id: Int { index }

    public init(index: Int, name: String, isDefault: Bool, language: String? = nil, isText: Bool = false) {
        self.index = index
        self.name = name
        self.isDefault = isDefault
        self.language = language
        self.isText = isText
    }
}

public struct PlaybackContext: Equatable, Sendable {
        public let chapters: [PlaybackChapter]
        public let segments: [PlaybackSegment]
        public let trickplay: TrickplaySpec?

        public init(
            chapters: [PlaybackChapter],
            segments: [PlaybackSegment],
            trickplay: TrickplaySpec?
        ) {
            self.chapters = chapters
            self.segments = segments
            self.trickplay = trickplay
        }

        public func chapter(at seconds: Double) -> PlaybackChapter? {
            chapters.last { $0.seconds <= seconds }
        }
}

/// A position in a video as people read it, such as 4:05 or 1:04:05.
public enum PlaybackTime {
    public static func text(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(max(seconds, 0)) : 0
        let hours = total / 3_600
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, total % 3_600 / 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

public struct PlaybackChapter: Codable, Equatable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let startTicks: Int64

        public init(id: Int, name: String, startTicks: Int64) {
            self.id = id
            self.name = name
            self.startTicks = startTicks
        }

        public var seconds: Double { Double(startTicks) / 10_000_000 }
}

public struct PlaybackSegment: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public let type: String
        public let startTicks: Int64
        public let endTicks: Int64

        public init(id: String, type: String, startTicks: Int64, endTicks: Int64) {
            self.id = id
            self.type = type
            self.startTicks = startTicks
            self.endTicks = endTicks
        }

        public var actionTitle: String? {
            switch type {
            case "Intro":
                return "Skip Intro"
            case "Recap":
                return "Skip Recap"
            case "Preview":
                return "Skip Preview"
            case "Outro":
                return "Skip Credits"
            default:
                return nil
            }
        }
}

public struct TrickplaySpec: Equatable, Sendable {
        public let width: Int
        public let thumbnailWidth: Int
        public let thumbnailHeight: Int
        public let tileWidth: Int
        public let tileHeight: Int
        public let thumbnailCount: Int
        public let intervalMilliseconds: Int

        public init(
            width: Int,
            thumbnailWidth: Int,
            thumbnailHeight: Int,
            tileWidth: Int,
            tileHeight: Int,
            thumbnailCount: Int,
            intervalMilliseconds: Int
        ) {
            self.width = width
            self.thumbnailWidth = thumbnailWidth
            self.thumbnailHeight = thumbnailHeight
            self.tileWidth = tileWidth
            self.tileHeight = tileHeight
            self.thumbnailCount = thumbnailCount
            self.intervalMilliseconds = intervalMilliseconds
        }

        public func tilePosition(for seconds: Double) -> TrickplayTilePosition? {
            guard intervalMilliseconds > 0 else { return nil }
            let thumbnailIndex = Int(seconds * 1_000) / intervalMilliseconds
            guard thumbnailIndex >= 0, thumbnailIndex < thumbnailCount else { return nil }
            let thumbnailsPerTile = tileWidth * tileHeight
            guard thumbnailsPerTile > 0 else { return nil }
            let position = thumbnailIndex % thumbnailsPerTile
            return TrickplayTilePosition(
                tileIndex: thumbnailIndex / thumbnailsPerTile,
                column: position % tileWidth,
                row: position / tileWidth
            )
        }
}

public struct TrickplayTilePosition: Equatable, Sendable {
    public let tileIndex: Int
    public let column: Int
    public let row: Int
}

struct PlaybackInfoResponse: Decodable {
    var mediaSources: [MediaSourceInfo]
    let playSessionId: String?
    let errorCode: String?

    enum CodingKeys: String, CodingKey {
        case mediaSources = "MediaSources"
        case playSessionId = "PlaySessionId"
        case errorCode = "ErrorCode"
    }
}

struct PlaybackMetadataResponse: Decodable {
        let chapters: [ChapterInfo]?
        let trickplay: [String: [String: TrickplayInfoDto?]]?

        enum CodingKeys: String, CodingKey {
            case chapters = "Chapters"
            case trickplay = "Trickplay"
        }
}

struct ChapterInfo: Decodable {
        let startPositionTicks: Int64
        let name: String?

        enum CodingKeys: String, CodingKey {
            case startPositionTicks = "StartPositionTicks"
            case name = "Name"
        }
}

struct TrickplayInfoDto: Decodable {
        let width: Int
        let height: Int
        let tileWidth: Int
        let tileHeight: Int
        let thumbnailCount: Int
        let interval: Int

        enum CodingKeys: String, CodingKey {
            case width = "Width"
            case height = "Height"
            case tileWidth = "TileWidth"
            case tileHeight = "TileHeight"
            case thumbnailCount = "ThumbnailCount"
            case interval = "Interval"
        }
}

struct MediaSegmentResult: Decodable {
        let items: [MediaSegmentDto]

        enum CodingKeys: String, CodingKey {
            case items = "Items"
        }
}

struct MediaSegmentDto: Decodable {
        let id: String
        let type: String
        let startTicks: Int64
        let endTicks: Int64

        enum CodingKeys: String, CodingKey {
            case id = "Id"
            case type = "Type"
            case startTicks = "StartTicks"
            case endTicks = "EndTicks"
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
    let runTimeTicks: Int64?
    let size: Int64?
    let mediaStreams: [MediaStream]?

    /// Whether the server will add subtitles to a prepared stream.
    func streamsSubtitles(requested: Int?) -> Bool {
        supportsDirectPlay != true && (requested ?? defaultSubtitleStreamIndex ?? -1) >= 0
    }

    /// Whether AVPlayer can open this file type directly.
    var isAppleContainer: Bool {
        let supported: Set = ["mp4", "m4v", "mov", "m4a", "mp3", "aac", "flac"]
        return (container ?? "").lowercased().split(separator: ",").contains { supported.contains(String($0)) }
    }

    /// The track to switch to so the viewer hears the language they picked before, if any.
    func audioIndex(for languages: PlaybackLanguages) -> Int? {
        guard let language = languages.audio else { return nil }
        let streams = (mediaStreams ?? []).filter { $0.type == "Audio" }
        let current = streams.first { $0.index == defaultAudioStreamIndex }
        guard current?.language != language else { return nil }
        let matches = streams.filter { $0.language == language }
        return (matches.first { $0.isDefault == true } ?? matches.first)?.index
    }

    /// The subtitles to switch to so they match what the viewer picked before, or -1 for none.
    func subtitleIndex(for languages: PlaybackLanguages) -> Int? {
        let current = defaultSubtitleStreamIndex ?? -1
        switch languages.subtitles {
        case nil:
            return nil
        case .off:
            return current < 0 ? nil : -1
        case .language(let language):
            let matches = (mediaStreams ?? []).filter { $0.type == "Subtitle" && $0.language == language }
            // Forced subtitles only cover a few lines, such as signs.
            guard let match = matches.first(where: { $0.isForced != true }) ?? matches.first,
                  match.index != current else {
                return nil
            }
            return match.index
        }
    }

    /// The audio track that should play but wouldn't if the original file were played as is.
    func audioIndexUnavailableInDirectPlay(requested: Int?) -> Int? {
        let audioStreams = (mediaStreams ?? []).filter { $0.type == "Audio" }
        guard audioStreams.count > 1,
              let wanted = requested ?? defaultAudioStreamIndex,
              let fileDefault = audioStreams.first(where: { $0.isDefault == true }) ?? audioStreams.first,
              wanted != fileDefault.index else {
            return nil
        }
        return wanted
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case container = "Container"
        case supportsDirectPlay = "SupportsDirectPlay"
        case supportsDirectStream = "SupportsDirectStream"
        case supportsTranscoding = "SupportsTranscoding"
        case transcodingUrl = "TranscodingUrl"
        case defaultAudioStreamIndex = "DefaultAudioStreamIndex"
        case defaultSubtitleStreamIndex = "DefaultSubtitleStreamIndex"
        case runTimeTicks = "RunTimeTicks"
        case size = "Size"
        case mediaStreams = "MediaStreams"
    }
}

struct MediaStream: Decodable {
    let type: String
    let index: Int
    let language: String?
    let title: String?
    let displayTitle: String?
    let localizedLanguage: String?
    let isDefault: Bool?
    let isForced: Bool?
    let isText: Bool?
    let width: Int?
    let height: Int?

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case index = "Index"
        case language = "Language"
        case title = "Title"
        case displayTitle = "DisplayTitle"
        case localizedLanguage = "LocalizedLanguage"
        case isDefault = "IsDefault"
        case isForced = "IsForced"
        case isText = "IsTextSubtitleStream"
        case width = "Width"
        case height = "Height"
    }
}

struct PlaybackInfoRequest: Encodable {
    let userID: String
    /// The server ignores the audio and subtitle choices unless the media source is named.
    var mediaSourceID: String?
    let startTimeTicks: Int64
    let maxStreamingBitrate: Int
    let maxAudioChannels: Int
    var audioStreamIndex: Int?
    let subtitleStreamIndex: Int?
    var deviceProfile: DeviceProfile
    var enableDirectPlay = true
    let enableDirectStream = true
    let enableTranscoding = true
    let allowVideoStreamCopy = true
    let allowAudioStreamCopy = true
    let alwaysBurnInSubtitleWhenTranscoding = false

    enum CodingKeys: String, CodingKey {
        case userID = "UserId"
        case mediaSourceID = "MediaSourceId"
        case startTimeTicks = "StartTimeTicks"
        case maxStreamingBitrate = "MaxStreamingBitrate"
        case maxAudioChannels = "MaxAudioChannels"
        case audioStreamIndex = "AudioStreamIndex"
        case subtitleStreamIndex = "SubtitleStreamIndex"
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
        DirectPlayProfile(type: "Video", videoCodec: "h264,hevc", audioCodec: "aac,ac3,eac3,mp3", container: "mp4,m4v,mov"),
        DirectPlayProfile(type: "Audio", videoCodec: nil, audioCodec: "aac,mp3,alac", container: "mp3,aac,m4a,mp4"),
        DirectPlayProfile(type: "Audio", videoCodec: nil, audioCodec: "flac", container: "flac")
    ]
    let transcodingProfiles: [TranscodingProfile]

    /// HEVC needs MP4 segments, but the server's own subtitle playlists are only in time with TS segments.
    init(usesServerSubtitlePlaylists: Bool = false) {
        transcodingProfiles = [
            TranscodingProfile(
                type: "Video",
                context: "Streaming",
                protocolName: "hls",
                container: usesServerSubtitlePlaylists ? "ts" : "mp4",
                videoCodec: usesServerSubtitlePlaylists ? "h264" : "hevc,h264",
                // The first one is used when the sound must be converted. The others keep surround sound as it is.
                audioCodec: "aac,ac3,eac3",
                copyTimestamps: true,
                enableSubtitlesInManifest: true
            ),
            Self.audioTranscodingProfile
        ]
        // AVPlayer can't load separate subtitle files, so text subtitles must be part of the stream.
        subtitleProfiles = [SubtitleProfile(format: "vtt", method: "Hls")]
    }

    /// A single file to keep on the device. The app shows its subtitles from files of their own.
    static let downloads = DeviceProfile(
        transcodingProfiles: [
            TranscodingProfile(
                type: "Video",
                context: "Streaming",
                protocolName: "http",
                container: "mp4",
                videoCodec: "hevc,h264",
                audioCodec: "aac,ac3,eac3",
                copyTimestamps: false,
                enableSubtitlesInManifest: false
            )
        ],
        subtitleProfiles: [SubtitleProfile(format: "vtt", method: "External")]
    )

    private init(transcodingProfiles: [TranscodingProfile], subtitleProfiles: [SubtitleProfile]) {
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

struct PlaybackStateInfo: Encodable {
    let itemID: String
    let mediaSourceID: String?
    let playSessionID: String?
    let playMethod: String
    let positionTicks: Int64
    let isPaused: Bool?
    let audioStreamIndex: Int?
    let subtitleStreamIndex: Int?
    let canSeek = true

    enum CodingKeys: String, CodingKey {
        case itemID = "ItemId"
        case mediaSourceID = "MediaSourceId"
        case playSessionID = "PlaySessionId"
        case playMethod = "PlayMethod"
        case positionTicks = "PositionTicks"
        case isPaused = "IsPaused"
        case audioStreamIndex = "AudioStreamIndex"
        case subtitleStreamIndex = "SubtitleStreamIndex"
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
