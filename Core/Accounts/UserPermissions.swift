import Foundation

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
