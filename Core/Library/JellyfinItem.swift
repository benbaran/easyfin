import Foundation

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
    public private(set) var genres: [String]?
    public private(set) var studios: [JellyfinStudio]?
    public internal(set) var people: [JellyfinPerson]?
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
    /// How many files the library has for this title, when it's in several.
    public let partCount: Int?
    /// Which of those files this is. Only the app says so.
    public let part: VideoPart?
    public let userData: UserData?
    /// The length of all the files together, once it's known.
    public var totalTicks: Int64?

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
        extraType: String? = nil,
        partCount: Int? = nil,
        part: VideoPart? = nil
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
        self.partCount = partCount
        self.part = part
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
        case partCount = "PartCount"
        case part = "CinewispPart"
        case userData = "UserData"
    }

    public var isSong: Bool { type == "Audio" }

    /// Whether the library can put together songs that go well with this.
    public var hasSimilarSongs: Bool {
        ["Audio", "MusicAlbum", "MusicArtist"].contains(type ?? "")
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
        minutes.map(Self.shortTime)
    }

    /// How long it takes to watch.
    var minutes: Int? {
        guard let runTimeTicks = totalTicks ?? (isSplit ? nil : runTimeTicks), runTimeTicks > 0 else { return nil }
        // "0m" would look like nothing to watch.
        return max(1, Int(runTimeTicks / 600_000_000))
    }

    private static func shortTime(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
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
        remainingMinutes.map { "\(Self.shortTime($0)) left" }
    }

    var remainingMinutes: Int? {
        guard !isSplit,
              let runTimeTicks,
              let playbackPositionTicks = userData?.playbackPositionTicks else {
            return nil
        }
        return max(1, Int((runTimeTicks - playbackPositionTicks) / 600_000_000))
    }

    /// The line under the title on the lock screen and in Control Center.
    public var nowPlayingArtist: String? {
        guard isSong else { return episodeLabel }
        guard let artists, !artists.isEmpty else { return nil }
        return artists.joined(separator: ", ")
    }

    /// The same item with some details replaced.
    public func copy(
        id: String? = nil,
        name: String? = nil,
        playlistItemID: String? = nil,
        runTimeTicks: Int64? = nil,
        part: VideoPart? = nil,
        userData: UserData? = nil
    ) -> JellyfinItem {
        var copy = JellyfinItem(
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
            runTimeTicks: runTimeTicks ?? self.runTimeTicks,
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
            extraType: extraType,
            partCount: partCount,
            part: part ?? self.part
        )
        copy.totalTicks = part == nil ? totalTicks : nil
        return copy
    }

    /// The item whose picture represents this one: songs usually share their album's cover, and a season
    /// without its own poster uses its show's.
    public var artworkSource: JellyfinItem {
        if type == "Season", imageTags?["Primary"] == nil, let seriesID, let seriesPictureTag {
            return Self.picture(id: seriesID, name: seriesName ?? name, type: "Series", tags: ["Primary": seriesPictureTag])
        }
        guard isSong, imageTags?["Primary"] == nil, let albumID else { return self }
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

    /// Whether this library lists the server's collections, as the app's own Collections page does.
    public var isCollectionsLibrary: Bool { collectionType == "boxsets" }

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

extension JellyfinItem {
    /// Lists say less about a title than its own page does.
    func filled(from older: JellyfinItem?) -> JellyfinItem {
        guard let older else { return self }
        var item = self
        item.genres = genres ?? older.genres
        item.studios = studios ?? older.studios
        item.people = people ?? older.people
        return item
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
