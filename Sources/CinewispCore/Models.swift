import Foundation

public struct RequestGeneration: Sendable, Equatable {
    private var value: UInt64

    public init() {
        value = 0
    }

    public var current: UInt64 {
        value
    }

    public mutating func begin() -> UInt64 {
        value &+= 1
        return value
    }

    public func isCurrent(_ generation: UInt64) -> Bool {
        value == generation
    }
}

public struct JellyfinSession: Codable, Equatable, Sendable {
    public let serverURL: URL
    public private(set) var accessToken: String
    public let userID: String
    public let username: String
    /// Which server this belongs to. Two homes can use the same address. Early versions didn't save it.
    public private(set) var serverID: String?
    /// Where the server answers now, when that isn't where the person signed in.
    private var otherAddress: URL?

    public init(serverURL: URL, accessToken: String, userID: String, username: String) {
        self.serverURL = serverURL
        self.accessToken = accessToken
        self.userID = userID
        self.username = username
    }

    /// Where to send requests. `serverURL` stays the same, because it identifies the profile.
    public var address: URL { otherAddress ?? serverURL }

    public func at(_ server: DiscoveredServer) -> JellyfinSession {
        var session = self
        session.serverID = server.id
        return session
    }

    /// For an address where someone else's server answers, which shouldn't see the sign-in.
    public var withoutAccess: JellyfinSession {
        var session = self
        session.accessToken = ""
        return session
    }

    public func using(_ address: URL) -> JellyfinSession {
        var session = self
        session.otherAddress = address == serverURL ? nil : address
        return session
    }
}

extension KeyedDecodingContainer where Key == JellyfinItem.CodingKeys {
    /// Servers sometimes leave out a name, and one such title shouldn't hide all the others.
    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        if key == .name {
            return try decodeIfPresent(type, forKey: key) ?? "Untitled"
        }
        guard let value = try decodeIfPresent(type, forKey: key) else {
            throw DecodingError.valueNotFound(type, .init(codingPath: codingPath + [key], debugDescription: "An item needs one."))
        }
        return value
    }
}

public struct SavedProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let serverName: String
    public let session: JellyfinSession
    public let lastUsed: Date

    public init(
        serverName: String,
        session: JellyfinSession,
        lastUsed: Date = .now
    ) {
        self.id = Self.identifier(for: session)
        self.serverName = serverName
        self.session = session
        self.lastUsed = lastUsed
    }

    public static func identifier(for session: JellyfinSession) -> String {
        "\(session.serverURL.absoluteString)|\(session.userID)"
    }
}

public struct JellyfinItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let type: String?
    public let overview: String?
    public let productionYear: Int?
    public let seriesName: String?
    public let parentIndexNumber: Int?
    public let indexNumber: Int?
    public let seriesID: String?
    public let artists: [String]?
    public let album: String?
    public let albumID: String?
    public let albumPictureTag: String?
    public let officialRating: String?
    public let communityRating: Double?
    public let genres: [String]?
    public let studios: [JellyfinStudio]?
    public let people: [JellyfinPerson]?
    public let runTimeTicks: Int64?
    public let imageTags: [String: String]?
    public let backdropImageTags: [String]?
    /// What a library holds, such as "movies" or "tvshows".
    public let collectionType: String?
    /// An episode's show has its own poster and wide picture.
    public let seriesPictureTag: String?
    public let parentThumbID: String?
    public let parentThumbTag: String?
    /// An episode borrows its show's scene and logo.
    public let parentBackdropID: String?
    public let parentBackdropTags: [String]?
    public let parentLogoID: String?
    public let parentLogoTag: String?
    public let playlistItemID: String?
    /// The files a library has for this title. Lists leave them out.
    public let copies: [VideoCopy]?
    /// What a video that belongs to another title is, such as "Trailer" or "DeletedScene".
    public let extraType: String?
    public let userData: UserData?

    public init(
        id: String,
        name: String,
        type: String?,
        overview: String?,
        productionYear: Int?,
        seriesName: String? = nil,
        parentIndexNumber: Int? = nil,
        indexNumber: Int? = nil,
        seriesID: String? = nil,
        artists: [String]? = nil,
        album: String? = nil,
        albumID: String? = nil,
        albumPictureTag: String? = nil,
        officialRating: String? = nil,
        communityRating: Double? = nil,
        genres: [String]? = nil,
        studios: [JellyfinStudio]? = nil,
        people: [JellyfinPerson]? = nil,
        runTimeTicks: Int64?,
        imageTags: [String: String]?,
        backdropImageTags: [String]?,
        userData: UserData?,
        playlistItemID: String? = nil,
        collectionType: String? = nil,
        seriesPictureTag: String? = nil,
        parentThumbID: String? = nil,
        parentThumbTag: String? = nil,
        parentBackdropID: String? = nil,
        parentBackdropTags: [String]? = nil,
        parentLogoID: String? = nil,
        parentLogoTag: String? = nil,
        copies: [VideoCopy]? = nil,
        extraType: String? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.overview = overview
        self.productionYear = productionYear
        self.seriesName = seriesName
        self.parentIndexNumber = parentIndexNumber
        self.indexNumber = indexNumber
        self.seriesID = seriesID
        self.artists = artists
        self.album = album
        self.albumID = albumID
        self.albumPictureTag = albumPictureTag
        self.officialRating = officialRating
        self.communityRating = communityRating
        self.genres = genres
        self.studios = studios
        self.people = people
        self.runTimeTicks = runTimeTicks
        self.imageTags = imageTags
        self.backdropImageTags = backdropImageTags
        self.playlistItemID = playlistItemID
        self.collectionType = collectionType
        self.seriesPictureTag = seriesPictureTag
        self.parentThumbID = parentThumbID
        self.parentThumbTag = parentThumbTag
        self.parentBackdropID = parentBackdropID
        self.parentBackdropTags = parentBackdropTags
        self.parentLogoID = parentLogoID
        self.parentLogoTag = parentLogoTag
        self.copies = copies
        self.extraType = extraType
        self.userData = userData
    }

    public enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case type = "Type"
        case overview = "Overview"
        case productionYear = "ProductionYear"
        case seriesName = "SeriesName"
        case parentIndexNumber = "ParentIndexNumber"
        case indexNumber = "IndexNumber"
        case seriesID = "SeriesId"
        case artists = "Artists"
        case album = "Album"
        case albumID = "AlbumId"
        case albumPictureTag = "AlbumPrimaryImageTag"
        case officialRating = "OfficialRating"
        case communityRating = "CommunityRating"
        case genres = "Genres"
        case studios = "Studios"
        case people = "People"
        case runTimeTicks = "RunTimeTicks"
        case imageTags = "ImageTags"
        case backdropImageTags = "BackdropImageTags"
        case playlistItemID = "PlaylistItemId"
        case collectionType = "CollectionType"
        case seriesPictureTag = "SeriesPrimaryImageTag"
        case parentThumbID = "ParentThumbItemId"
        case parentThumbTag = "ParentThumbImageTag"
        case parentBackdropID = "ParentBackdropItemId"
        case parentBackdropTags = "ParentBackdropImageTags"
        case parentLogoID = "ParentLogoItemId"
        case parentLogoTag = "ParentLogoImageTag"
        case copies = "MediaSources"
        case extraType = "ExtraType"
        case userData = "UserData"
    }

    public var isPlayable: Bool {
        switch type {
        case "Movie", "Episode", "Video", "MusicVideo", "Trailer", "Audio":
            return true
        default:
            return false
        }
    }

    /// Whether this is a single video that can be saved on a device.
    public var isDownloadable: Bool {
        isPlayable && type != "Audio"
    }

    /// Whether someone can mark this as watched. Marking a show or season marks all its episodes.
    public var canBeWatched: Bool {
        ["Movie", "Episode", "Video", "MusicVideo", "Series", "Season"].contains(type ?? "")
    }

    /// Whether a playlist can hold this. Adding a show or an album adds everything in it.
    public var canBeInPlaylist: Bool {
        isPlayable || ["Series", "Season", "MusicAlbum"].contains(type ?? "")
    }

    /// Libraries, playlists, and people can't be favorites here.
    public var canBeFavorite: Bool {
        !["CollectionFolder", "UserView", "Folder", "Playlist", "Person"].contains(type ?? "Folder")
    }

    /// Whether playback stopped partway through.
    public var hasProgress: Bool {
        (userData?.playbackPositionTicks ?? 0) > 0
    }

    /// Whether this opens a page of its own, rather than a list of what's inside.
    public var hasDetails: Bool {
        type == "Series" || isPlayable
    }

    public var isPlaylist: Bool {
        type == "Playlist"
    }

    public var duration: String? {
        guard let runTimeTicks, runTimeTicks > 0 else { return nil }
        // "0m" would look like nothing to watch.
        let minutes = max(1, Int(runTimeTicks / 600_000_000))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    /// What kind of extra this is, in plain words. `nil` when its name already says so.
    public var extraLabel: String? {
        let label: String? = switch extraType {
        case "Trailer": "Trailer"
        case "BehindTheScenes": "Behind the Scenes"
        case "DeletedScene": "Deleted Scene"
        case "Interview": "Interview"
        case "Featurette": "Featurette"
        case "Short": "Short Film"
        case "Clip", "Scene": "Clip"
        default: nil
        }
        return label == name ? nil : label
    }

    public var remainingDuration: String? {
        guard let runTimeTicks,
              let playbackPositionTicks = userData?.playbackPositionTicks else {
            return nil
        }
        let remainingMinutes = max(1, Int((runTimeTicks - playbackPositionTicks) / 600_000_000))
        return remainingMinutes >= 60
            ? "\(remainingMinutes / 60)h \(remainingMinutes % 60)m left"
            : "\(remainingMinutes)m left"
    }

    /// The line under the title on the lock screen and in Control Center.
    public var nowPlayingArtist: String? {
        guard type == "Audio" else { return episodeLabel }
        guard let artists, !artists.isEmpty else { return nil }
        return artists.joined(separator: ", ")
    }

    /// The same item with some details replaced.
    public func copy(
        id: String? = nil,
        name: String? = nil,
        playlistItemID: String? = nil,
        userData: UserData? = nil
    ) -> JellyfinItem {
        JellyfinItem(
            id: id ?? self.id,
            name: name ?? self.name,
            type: type,
            overview: overview,
            productionYear: productionYear,
            seriesName: seriesName,
            parentIndexNumber: parentIndexNumber,
            indexNumber: indexNumber,
            seriesID: seriesID,
            artists: artists,
            album: album,
            albumID: albumID,
            albumPictureTag: albumPictureTag,
            officialRating: officialRating,
            communityRating: communityRating,
            genres: genres,
            studios: studios,
            people: people,
            runTimeTicks: runTimeTicks,
            imageTags: imageTags,
            backdropImageTags: backdropImageTags,
            userData: userData ?? self.userData,
            playlistItemID: playlistItemID ?? self.playlistItemID,
            collectionType: collectionType,
            seriesPictureTag: seriesPictureTag,
            parentThumbID: parentThumbID,
            parentThumbTag: parentThumbTag,
            parentBackdropID: parentBackdropID,
            parentBackdropTags: parentBackdropTags,
            parentLogoID: parentLogoID,
            parentLogoTag: parentLogoTag,
            copies: copies,
            extraType: extraType
        )
    }

    /// The item whose picture represents this one: songs usually share their album's cover, and a season
    /// without its own poster uses its show's.
    public var artworkSource: JellyfinItem {
        if type == "Season", imageTags?["Primary"] == nil, let seriesID, let seriesPictureTag {
            return Self.picture(id: seriesID, name: seriesName ?? name, type: "Series", tags: ["Primary": seriesPictureTag])
        }
        guard type == "Audio", imageTags?["Primary"] == nil, let albumID else { return self }
        return JellyfinItem(
            id: albumID, name: album ?? name, type: "MusicAlbum", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: albumPictureTag.map { ["Primary": $0] }, backdropImageTags: nil, userData: nil
        )
    }

    /// The show an episode belongs to, for its poster. Other items represent themselves.
    public var posterSource: JellyfinItem {
        guard type == "Episode", let seriesID, let seriesPictureTag else { return self }
        return Self.picture(id: seriesID, name: seriesName ?? name, type: "Series", tags: ["Primary": seriesPictureTag])
    }

    /// The best wide picture: one that includes the title, then a scene, then the main picture.
    var wideArtwork: (item: JellyfinItem, type: String) {
        // An extra can have its title's scene, which would make all of them look the same.
        if extraType != nil, imageTags?["Primary"] != nil {
            return (self, "Primary")
        }
        if imageTags?["Thumb"] != nil {
            return (self, "Thumb")
        }
        if let parentThumbID, let parentThumbTag {
            return (Self.picture(id: parentThumbID, name: name, type: type, tags: ["Thumb": parentThumbTag]), "Thumb")
        }
        let hasOnlyMainPicture = backdropImageTags?.isEmpty != false && imageTags?["Primary"] != nil
        return (self, hasOnlyMainPicture ? "Primary" : "Backdrop")
    }

    /// A scene without a title, for the back of a screen. An episode uses its show's.
    var sceneArtwork: (item: JellyfinItem, type: String) {
        if backdropImageTags?.isEmpty == false {
            return (self, "Backdrop")
        }
        if let parentBackdropID, let tags = parentBackdropTags, !tags.isEmpty {
            return (Self.picture(id: parentBackdropID, name: name, type: type, tags: [:], scenes: tags), "Backdrop")
        }
        return wideArtwork
    }

    /// The item whose own drawn name represents this one, if it has any.
    public var logoSource: JellyfinItem? {
        if imageTags?["Logo"] != nil {
            return self
        }
        guard let parentLogoID, let parentLogoTag else { return nil }
        return Self.picture(id: parentLogoID, name: seriesName ?? name, type: "Series", tags: ["Logo": parentLogoTag])
    }

    private static func picture(
        id: String,
        name: String,
        type: String?,
        tags: [String: String],
        scenes: [String]? = nil
    ) -> JellyfinItem {
        JellyfinItem(
            id: id, name: name, type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: tags, backdropImageTags: scenes, userData: nil
        )
    }

    /// Whether Home shows what's new in this library. Collections and playlists hold titles from other libraries.
    public var hasNewTitles: Bool {
        !["boxsets", "playlists", "livetv", "books", "folders"].contains(collectionType ?? "")
    }

    /// The symbol shown when an item has no picture.
    public var placeholderSymbol: String {
        switch type {
        case "Series", "Season", "Episode":
            return "tv"
        case "Audio", "MusicAlbum", "MusicArtist":
            return "music.note"
        case "Person":
            return "person.fill"
        case "CollectionFolder", "BoxSet", "Folder", "Playlist":
            return switch collectionType {
            case "movies": "film"
            case "tvshows": "tv"
            case "music": "music.note"
            default: "rectangle.stack"
            }
        default:
            return "film"
        }
    }

    /// An episode's number and name, for a card that already names its show.
    public var numberedName: String? {
        guard let parentIndexNumber, let indexNumber else { return name }
        return "S\(parentIndexNumber) E\(indexNumber) · \(name)"
    }

    /// "S2 E4", for a button that says which episode it plays.
    public var episodeNumber: String? {
        guard let parentIndexNumber, let indexNumber else { return nil }
        return "S\(parentIndexNumber) E\(indexNumber)"
    }

    /// "4. A New Beginning", for a list of one season's episodes.
    public var nameInSeason: String {
        indexNumber.map { "\($0). \(name)" } ?? name
    }

    public var episodeLabel: String? {
        if let seriesName,
           let parentIndexNumber,
           let indexNumber {
            return "\(seriesName) · S\(parentIndexNumber) E\(indexNumber)"
        }
        return seriesName
    }
}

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

    public init(
        playbackPositionTicks: Int64?,
        played: Bool?,
        playedPercentage: Double? = nil,
        isFavorite: Bool? = nil
    ) {
        self.playbackPositionTicks = playbackPositionTicks
        self.played = played
        self.playedPercentage = playedPercentage
        self.isFavorite = isFavorite
    }

    public enum CodingKeys: String, CodingKey {
        case playbackPositionTicks = "PlaybackPositionTicks"
        case played = "Played"
        case playedPercentage = "PlayedPercentage"
        case isFavorite = "IsFavorite"
    }
}

public struct JellyfinStudio: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
    }
}

public struct JellyfinPerson: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String?
    public let role: String?
    public let type: String?
    public let primaryImageTag: String?

    public init(id: String, name: String?, role: String?, type: String?, primaryImageTag: String?) {
        self.id = id
        self.name = name
        self.role = role
        self.type = type
        self.primaryImageTag = primaryImageTag
    }

    public enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case role = "Role"
        case type = "Type"
        case primaryImageTag = "PrimaryImageTag"
    }

    /// The person as an item, so their picture loads like any other.
    public var item: JellyfinItem {
        JellyfinItem(
            id: id, name: name ?? "Unknown", type: "Person", overview: nil, productionYear: nil, runTimeTicks: nil,
            imageTags: primaryImageTag.map { ["Primary": $0] }, backdropImageTags: nil, userData: nil
        )
    }
}

extension JellyfinPerson {
    /// Who they play, or how they helped.
    public var credit: String {
        role.flatMap { $0.isEmpty ? nil : $0 } ?? type ?? ""
    }
}

extension Array where Element == JellyfinPerson {
    /// Everyone once, with all their credits. The server lists someone again for each one.
    public var credits: [JellyfinPerson] {
        var order: [String] = []
        var people: [String: JellyfinPerson] = [:]
        for person in self {
            guard let known = people[person.id] else {
                order.append(person.id)
                people[person.id] = person
                continue
            }
            let credits = [known.credit, person.credit].filter { !$0.isEmpty }
            people[person.id] = JellyfinPerson(
                id: known.id,
                name: known.name,
                role: known.credit == person.credit ? known.credit : credits.joined(separator: ", "),
                type: known.type,
                primaryImageTag: known.primaryImageTag ?? person.primaryImageTag
            )
        }
        return order.compactMap { people[$0] }
    }
}

public struct ItemsResponse: Codable, Sendable {
    public let items: [JellyfinItem]
    public let totalRecordCount: Int

    public init(items: [JellyfinItem], totalRecordCount: Int) {
        self.items = items
        self.totalRecordCount = totalRecordCount
    }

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
