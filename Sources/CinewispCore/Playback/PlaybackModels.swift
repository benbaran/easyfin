import Foundation

public struct PlaybackPreparationGeneration: Sendable, Equatable {
    /// The latest preparation, to compare with after a wait.
    public private(set) var current: UInt64

    public init() {
        current = 0
    }

    public mutating func begin() -> UInt64 {
        current &+= 1
        return current
    }

    public func isCurrent(_ generation: UInt64) -> Bool {
        current == generation
    }
}

public struct PlaybackPlan: Equatable, Sendable {
    public let itemID: String
    public let url: URL
    public let mediaSourceID: String?
    public let playSessionID: String?
    public let playMethod: String
    public let startTimeTicks: Int64
    public var audioTracks: [PlaybackTrack]
    public var subtitleTracks: [PlaybackTrack]
    public var selectedAudioIndex: Int?
    public var selectedSubtitleIndex: Int?
    /// Whether the stream's subtitles are only in time once `SubtitlePlaylist` has corrected them.
    public let needsSubtitleCorrection: Bool
    /// Whether the stream holds every text subtitle, each of them in time, so the player can change them by itself.
    public let holdsTextSubtitles: Bool
    /// Whether this is an original that starts in another language than the chosen one, until the player is told.
    public let needsSoundChoice: Bool
    /// Whether the server makes a new picture while the video plays, which takes much longer than sending the file.
    public let isConverted: Bool
    /// How long the server says this version is, in seconds.
    public let duration: Double?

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
        needsSubtitleCorrection: Bool = false,
        holdsTextSubtitles: Bool = false,
        needsSoundChoice: Bool = false,
        isConverted: Bool = false,
        duration: Double? = nil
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
        self.holdsTextSubtitles = holdsTextSubtitles
        self.needsSoundChoice = needsSoundChoice
        self.isConverted = isConverted
        self.duration = duration
    }

    /// Whether the player gets the file as it is, with everything in it.
    public var isOriginal: Bool { playMethod == "DirectPlay" }

    /// Whether the server could start at the beginning first, only to make the opening of an MP4 stream.
    /// See `SubtitlePlaylist`.
    public var resumesMP4Stream: Bool {
        guard startTimeTicks > 0, url.path.lowercased().hasSuffix(".m3u8") else { return false }
        return URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems?.contains {
            $0.name.lowercased() == "segmentcontainer" && $0.value?.lowercased() == "mp4"
        } == true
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
    /// Whether these are in a file of their own, next to the video.
    public let isExternal: Bool

    public var id: Int { index }

    public init(index: Int, name: String, isDefault: Bool, language: String? = nil, isText: Bool = false, isExternal: Bool = false) {
        self.index = index
        self.name = name
        self.isDefault = isDefault
        self.language = language
        self.isText = isText
        self.isExternal = isExternal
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

        /// How many sheets hold all the thumbnails.
        public var tileCount: Int {
            let thumbnailsPerTile = tileWidth * tileHeight
            guard thumbnailsPerTile > 0 else { return 0 }
            return (thumbnailCount + thumbnailsPerTile - 1) / thumbnailsPerTile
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
