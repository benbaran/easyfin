import Foundation

/// Something that was just marked, or watched, so every screen that shows it can catch up.
public struct ItemChange: Equatable, Sendable {
    public let itemID: String
    public let userData: UserData

    public init(itemID: String, userData: UserData) {
        self.itemID = itemID
        self.userData = userData
    }
}

extension Array where Element == JellyfinItem {
    /// The same list with a change applied wherever its item appears.
    public func applying(_ change: ItemChange) -> [JellyfinItem] {
        map { $0.id == change.itemID ? $0.copy(userData: change.userData) : $0 }
    }
}

public struct UserData: Codable, Equatable, Hashable, Sendable {
    public let playbackPositionTicks: Int64?
    public let played: Bool?
    public let playedPercentage: Double?
    public let isFavorite: Bool?
    /// As the server writes it.
    public let lastPlayed: String?

    public init(
        playbackPositionTicks: Int64?,
        played: Bool?,
        playedPercentage: Double? = nil,
        isFavorite: Bool? = nil,
        lastPlayed: String? = nil
    ) {
        self.playbackPositionTicks = playbackPositionTicks
        self.played = played
        self.playedPercentage = playedPercentage
        self.isFavorite = isFavorite
        self.lastPlayed = lastPlayed
    }

    public enum CodingKeys: String, CodingKey {
        case playbackPositionTicks = "PlaybackPositionTicks"
        case played = "Played"
        case playedPercentage = "PlayedPercentage"
        case isFavorite = "IsFavorite"
        case lastPlayed = "LastPlayedDate"
    }
}
