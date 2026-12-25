import Foundation

/// The rows that search results are sorted into, in display order.
public enum SearchGroup: String, CaseIterable, Identifiable, Sendable {
    case movies
    case shows
    case episodes
    case collections
    case music
    case videos

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .movies:
            return "Movies"
        case .shows:
            return "Shows"
        case .episodes:
            return "Episodes"
        case .collections:
            return "Collections"
        case .music:
            return "Music"
        case .videos:
            return "Other Videos"
        }
    }

    public var itemTypes: [String] {
        switch self {
        case .movies:
            return ["Movie"]
        case .shows:
            return ["Series"]
        case .episodes:
            return ["Episode"]
        case .collections:
            return ["BoxSet"]
        case .music:
            return ["MusicArtist", "MusicAlbum", "Audio"]
        case .videos:
            return ["Video", "MusicVideo"]
        }
    }
}
