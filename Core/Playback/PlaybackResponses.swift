import Foundation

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

/// See `PlaybackPlan.needsSubtitleCorrection` and `PlaybackPlan.holdsTextSubtitles`.
struct PreparedSubtitles: Equatable {
    let needCorrection: Bool
    let holdEveryText: Bool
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

    /// What a stream made by the server knows about subtitles. It lists every text, whichever was asked for, but none
    /// once it draws others into the picture.
    func preparedSubtitles(_ requested: Int?, _ usesServerPlaylists: Bool) -> PreparedSubtitles {
        let subtitles = (mediaStreams ?? []).filter { $0.type == "Subtitle" }
        let chosen = subtitles.first { $0.index == requested ?? defaultSubtitleStreamIndex }
        let listsText = chosen?.isText != false && subtitles.contains { $0.isText == true }
        let streamsChosen = streamsSubtitles(requested: requested)
        return PreparedSubtitles(
            needCorrection: !usesServerPlaylists && (streamsChosen || listsText),
            // The server's own lists are only in time in the kind of stream that's made for them.
            holdEveryText: listsText && (!usesServerPlaylists || streamsChosen)
        )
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
        return (matches.first { $0.isDefault == true } ?? matches.first { !$0.isExtra } ?? matches.first)?.index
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
    let isExternal: Bool?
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
        case isExternal = "IsExternal"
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
    var enableDirectStream = true
    let enableTranscoding = true
    var allowVideoStreamCopy = true
    var allowAudioStreamCopy = true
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
