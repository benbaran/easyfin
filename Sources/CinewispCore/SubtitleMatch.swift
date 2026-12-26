import Foundation

/// Subtitles that the server found elsewhere and can add to a video.
public struct SubtitleMatch: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// Whether they were made for this exact file, so they should be in time.
    public let isExactMatch: Bool
    public let describesSounds: Bool
    public let isMachineTranslated: Bool
    public let downloadCount: Int
    /// Whether they only cover a few lines, such as signs.
    let isPartial: Bool

    public init(
        id: String,
        name: String,
        isExactMatch: Bool = false,
        describesSounds: Bool = false,
        isMachineTranslated: Bool = false,
        downloadCount: Int = 0,
        isPartial: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isExactMatch = isExactMatch
        self.describesSounds = describesSounds
        self.isMachineTranslated = isMachineTranslated
        self.downloadCount = downloadCount
        self.isPartial = isPartial
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        isExactMatch = try values.decodeIfPresent(Bool.self, forKey: .isExactMatch) ?? false
        describesSounds = try values.decodeIfPresent(Bool.self, forKey: .describesSounds) ?? false
        let isAITranslated = try values.decodeIfPresent(Bool.self, forKey: .isAITranslated) ?? false
        isMachineTranslated = try values.decodeIfPresent(Bool.self, forKey: .isMachineTranslated) ?? false || isAITranslated
        downloadCount = try values.decodeIfPresent(Int.self, forKey: .downloadCount) ?? 0
        isPartial = try values.decodeIfPresent(Bool.self, forKey: .isPartial) ?? false
    }

    /// The most promising first: made for this file, then translated by people, then popular.
    static func ranked(_ matches: [SubtitleMatch]) -> [SubtitleMatch] {
        matches
            .filter { !$0.isPartial }
            .sorted { first, second in
                if first.isExactMatch != second.isExactMatch { return first.isExactMatch }
                if first.isMachineTranslated != second.isMachineTranslated { return second.isMachineTranslated }
                return first.downloadCount > second.downloadCount
            }
    }

    private enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case isExactMatch = "IsHashMatch"
        case describesSounds = "HearingImpaired"
        case isMachineTranslated = "MachineTranslated"
        case isAITranslated = "AiTranslated"
        case downloadCount = "DownloadCount"
        case isPartial = "Forced"
    }
}

public struct MediaTracks: Equatable, Sendable {
    public let audio: [PlaybackTrack]
    public let subtitles: [PlaybackTrack]

    /// The subtitles that weren't in an earlier list, or `nil` if there are none yet.
    public func subtitlesAdded(since earlier: MediaTracks) -> PlaybackTrack? {
        guard subtitles.count > earlier.subtitles.count else { return nil }
        var known = earlier.subtitles.map(Self.description)
        for track in subtitles {
            guard let index = known.firstIndex(of: Self.description(of: track)) else { return track }
            known.remove(at: index)
        }
        return nil
    }

    /// The same audio track under its new number.
    public func audioIndex(matching index: Int?, in earlier: MediaTracks) -> Int? {
        guard let position = earlier.audio.firstIndex(where: { $0.index == index }),
              audio.indices.contains(position) else { return index }
        return audio[position].index
    }

    private static func description(of track: PlaybackTrack) -> String {
        "\(track.language ?? "")/\(track.name)"
    }
}

struct MediaStreamsResponse: Decodable {
    let mediaStreams: [MediaStream]

    enum CodingKeys: String, CodingKey {
        case mediaStreams = "MediaStreams"
    }
}

struct UserPermissions: Decodable {
    let policy: UserPolicy?

    var canAddSubtitles: Bool { policy?.isAdministrator == true || policy?.managesSubtitles == true }

    enum CodingKeys: String, CodingKey {
        case policy = "Policy"
    }
}

struct UserPolicy: Decodable {
    let isAdministrator: Bool?
    let managesSubtitles: Bool?
    let allowsDownloads: Bool?

    enum CodingKeys: String, CodingKey {
        case isAdministrator = "IsAdministrator"
        case managesSubtitles = "EnableSubtitleManagement"
        case allowsDownloads = "EnableContentDownloading"
    }
}
