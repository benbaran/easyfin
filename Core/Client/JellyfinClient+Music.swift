import Foundation

/// Artists, albums, and songs.
extension JellyfinClient {
    public func musicArtistPage(
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize
    ) async throws -> ItemsResponse {
        try await libraryRequest(
            path: "Artists",
            query: [
                "userId": session.userID,
                "startIndex": String(startIndex),
                "limit": String(limit),
                "sortBy": "SortName",
                "sortOrder": "Ascending"
            ]
        )
    }

    public func musicAlbumPage(
        artistID: String? = nil,
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize
    ) async throws -> ItemsResponse {
        var query = [
            "startIndex": String(startIndex),
            "limit": String(limit),
            "userId": session.userID,
            "includeItemTypes": "MusicAlbum",
            "recursive": "true",
            "sortBy": "SortName",
            "sortOrder": "Ascending"
        ]
        if let artistID {
            query["artistIds"] = artistID
        }
        return try await libraryRequest(path: "Items", query: query)
    }

    public func musicSongPage(
        albumID: String? = nil,
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize,
        isRandom: Bool = false
    ) async throws -> ItemsResponse {
        let order = albumID == nil ? "SortName" : "ParentIndexNumber,IndexNumber,SortName"
        var query = [
            "startIndex": String(startIndex),
            "limit": String(limit),
            "userId": session.userID,
            "includeItemTypes": "Audio",
            "recursive": "true",
            "sortBy": isRandom ? "Random" : order,
            "sortOrder": "Ascending"
        ]
        if let albumID {
            query["parentId"] = albumID
        }
        return try await isRandom
            ? request(path: "Items", query: query) : libraryRequest(path: "Items", query: query)
    }

    /// A mix that the server puts together for a song, an album, or an artist.
    public func similarSongs(to item: JellyfinItem, limit: Int = 100) async throws -> [JellyfinItem] {
        let mix: ItemsResponse = try await request(
            path: "Items/\(item.id)/InstantMix",
            query: ["userId": session.userID, "limit": String(limit)]
        )
        return mix.items.filter(\.isSong)
    }

    /// - Returns: `nil` if the library doesn't have the words of this song.
    public func lyrics(of songID: String) async throws -> Lyrics? {
        do {
            let answer: LyricsResponse = try await request(path: "Audio/\(songID)/Lyrics", query: [:])
            return Lyrics((answer.lines ?? []).map { ($0.text ?? "", $0.startTicks) })
        } catch JellyfinClientError.requestFailed(404) {
            return nil
        }
    }
}

private struct LyricsResponse: Decodable {
    let lines: [LyricsResponseLine]?

    enum CodingKeys: String, CodingKey {
        case lines = "Lyrics"
    }
}

private struct LyricsResponseLine: Decodable {
    let text: String?
    let startTicks: Int64?

    enum CodingKeys: String, CodingKey {
        case text = "Text"
        case startTicks = "Start"
    }
}
