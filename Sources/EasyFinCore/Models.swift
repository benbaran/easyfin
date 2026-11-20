import Foundation

public struct JellyfinSession: Codable, Equatable, Sendable {
    public let serverURL: URL
    public let accessToken: String
    public let userID: String
    public let username: String

    public init(serverURL: URL, accessToken: String, userID: String, username: String) {
        self.serverURL = serverURL
        self.accessToken = accessToken
        self.userID = userID
        self.username = username
    }
}

public struct JellyfinItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let type: String?
    public let overview: String?
    public let productionYear: Int?
    public let runTimeTicks: Int64?
    public let imageTags: [String: String]?
    public let backdropImageTags: [String]?
    public let userData: UserData?

    public enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case type = "Type"
        case overview = "Overview"
        case productionYear = "ProductionYear"
        case runTimeTicks = "RunTimeTicks"
        case imageTags = "ImageTags"
        case backdropImageTags = "BackdropImageTags"
        case userData = "UserData"
    }

    public var isPlayable: Bool {
        switch type {
        case "Movie", "Episode", "Video", "MusicVideo", "Trailer":
            return true
        default:
            return false
        }
    }

    public var duration: String? {
        guard let runTimeTicks else { return nil }
        let minutes = Int(runTimeTicks / 600_000_000)
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

public struct UserData: Codable, Equatable, Hashable, Sendable {
    public let playbackPositionTicks: Int64?
    public let played: Bool?

    public enum CodingKeys: String, CodingKey {
        case playbackPositionTicks = "PlaybackPositionTicks"
        case played = "Played"
    }
}

public struct ItemsResponse: Codable, Sendable {
    public let items: [JellyfinItem]
    public let totalRecordCount: Int

    public enum CodingKeys: String, CodingKey {
        case items = "Items"
        case totalRecordCount = "TotalRecordCount"
    }
}

struct AuthenticationResult: Codable {
    let accessToken: String
    let user: AuthenticatedUser

    enum CodingKeys: String, CodingKey {
        case accessToken = "AccessToken"
        case user = "User"
    }
}

struct AuthenticatedUser: Codable {
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
    }
}
