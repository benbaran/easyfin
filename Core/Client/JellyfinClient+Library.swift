import Foundation

/// What the library holds, and what someone has watched.
extension JellyfinClient {
    public func libraries() async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "UserViews",
            query: ["userId": session.userID, "includeExternalContent": "false"]
        )
        // The app has nothing to show for live TV and books, and playlists have their own place in My Lists.
        return result.items.filter { !["livetv", "books", "playlists"].contains($0.collectionType ?? "") }
    }

    public func resumeItems(limit: Int = 20) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "UserItems/Resume",
            query: [
                "userId": session.userID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags,SeriesName,ParentIndexNumber,IndexNumber",
                "enableUserData": "true",
                "mediaTypes": "Video"
            ]
        )
        return result.items
    }

    public func nextUpItems(limit: Int = 20) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await request(
            path: "Shows/NextUp",
            query: [
                "userId": session.userID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags,SeriesName,ParentIndexNumber,IndexNumber",
                "enableUserData": "true",
                "enableImages": "true",
                "enableResumable": "true",
                "enableRewatching": "false"
            ]
        )
        return result.items
    }

    /// The episode of a show that someone should watch next: where they stopped, or else the first one.
    public func episodeToPlay(in series: JellyfinItem, seasons: [JellyfinItem]) async throws -> JellyfinItem? {
        let next: ItemsResponse = try await libraryRequest(
            path: "Shows/NextUp",
            query: [
                "userId": session.userID,
                "seriesId": series.id,
                "limit": "1",
                "fields": "Overview",
                "enableUserData": "true",
                "enableResumable": "true"
            ],
            orElse: { Self.episodeToPlay(of: series.id, in: $0) }
        )
        if let episode = next.items.first { return episode }
        // Specials aren't where a show begins.
        guard let season = seasons.first(where: { $0.indexNumber != 0 }) ?? seasons.first else { return nil }
        let first: ItemsResponse = try await libraryRequest(
            path: "Shows/\(series.id)/Episodes",
            query: ["userId": session.userID, "seasonId": season.id, "limit": "1", "enableUserData": "true"]
        )
        return first.items.first
    }

    /// What's new in one library. Several new episodes of a show appear as the show.
    public func latestItems(in libraryID: String, limit: Int = 18) async throws -> [JellyfinItem] {
        try await request(
            path: "Items/Latest",
            query: [
                "userId": session.userID,
                "parentId": libraryID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags,SeriesName,ParentIndexNumber,IndexNumber",
                "enableUserData": "true",
                "groupItems": "true"
            ]
        )
    }

    public func featuredCollections(limit: Int = 12) async throws -> [JellyfinItem] {
        var filters = LibraryFilters.defaults
        filters.collectionsOnly = true
        filters.sort = .name
        return try await itemPage(filters: filters, limit: limit).items
    }

    public func nextEpisode(after item: JellyfinItem) async throws -> JellyfinItem? {
        guard item.type == "Episode" else { return nil }
        if let seriesID = item.seriesID {
            // Next Up can still list the episode being watched, so ask for the series order instead.
            let result: ItemsResponse = try await request(
                path: "Shows/\(seriesID)/Episodes",
                query: [
                    "userId": session.userID,
                    "startItemId": item.id,
                    "limit": "2",
                    "isMissing": "false",
                    "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags",
                    "enableUserData": "true"
                ]
            )
            return result.items.first { $0.id != item.id }
        }
        guard let seriesName = item.seriesName else { return nil }
        let candidates = try await nextUpItems(limit: 40)
        return candidates.first { $0.seriesName == seriesName && $0.id != item.id }
    }

    public func itemPage(
        parentID: String? = nil,
        personID: String? = nil,
        searchTerm: String? = nil,
        itemTypes: [String] = [],
        filters: LibraryFilters = .defaults,
        startIndex: Int = 0,
        limit: Int = ItemPages.defaultPageSize
    ) async throws -> ItemsResponse {
        if let searchTerm, !searchTerm.isEmpty, answerSource == .saved {
            return try await savedPage(searchTerm: searchTerm, itemTypes: itemTypes, startIndex: startIndex, limit: limit)
        }
        var query = [
            "userId": session.userID,
            "startIndex": String(startIndex),
            "limit": String(limit),
            // Names settle ties, so items keep their order from one page to the next.
            "sortBy": filters.sort == .name ? filters.sort.rawValue : "\(filters.sort.rawValue),SortName",
            "sortOrder": filters.sort.order,
            "recursive": "false",
            "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags"
        ]
        if let parentID {
            query["parentId"] = parentID
        }
        if let searchTerm, !searchTerm.isEmpty {
            query["searchTerm"] = searchTerm
            query["recursive"] = "true"
        }
        if let personID {
            query["personIds"] = personID
            query["recursive"] = "true"
        }
        var itemTypes = itemTypes
        if parentID == nil, filters.genre != nil || filters.studio != nil {
            // Without a library to look in, the server would otherwise only look at the libraries themselves.
            query["recursive"] = "true"
            itemTypes = itemTypes.isEmpty ? Self.titleTypes : itemTypes
        }
        if !itemTypes.isEmpty {
            query["includeItemTypes"] = itemTypes.joined(separator: ",")
        }
        Self.apply(filters, to: &query)
        // What someone looked for is theirs, and would rarely be asked again.
        guard searchTerm == nil else { return try await request(path: "Items", query: query) }
        return try await libraryRequest(path: "Items", query: query) { [itemTypes] titles in
            let known = Self.known(in: titles, parentID: parentID, personID: personID, itemTypes: itemTypes)
            return known.isEmpty ? nil : Self.page(of: known, startIndex: startIndex, limit: limit)
        }
    }

    private static func apply(_ filters: LibraryFilters, to query: inout [String: String]) {
        if let genre = filters.genre {
            query["genres"] = genre
        }
        if let studio = filters.studio {
            query["studios"] = studio
        }
        if let year = filters.year {
            query["years"] = String(year)
        }
        switch filters.watch {
        case .any:
            break
        case .watched:
            query["isPlayed"] = "true"
        case .unwatched:
            query["isPlayed"] = "false"
        }
        if filters.favoritesOnly {
            query["isFavorite"] = "true"
        }
        if filters.collectionsOnly {
            query["includeItemTypes"] = "BoxSet"
            query["recursive"] = "true"
        }
    }

    private static let titleTypes = ["Movie", "Series"]

    /// The kinds of movies and shows in every library.
    public func genres() async throws -> [String] {
        let response: ItemsResponse = try await libraryRequest(path: "Genres", query: [
            "userId": session.userID,
            "includeItemTypes": Self.titleTypes.joined(separator: ","),
            "sortBy": "SortName",
            "sortOrder": "Ascending",
            "enableImages": "false"
        ])
        return response.items.map(\.name)
    }

    public func filterOptions(parentID: String?) async throws -> LibraryFilterOptions {
        var genreQuery = [
            "userId": session.userID,
            "limit": "100",
            "sortBy": "SortName",
            "sortOrder": "Ascending",
            "enableImages": "false"
        ]
        var studioQuery = genreQuery
        var yearQuery = [
            "limit": "100",
            "sortOrder": "Descending"
        ]
        if let parentID {
            genreQuery["parentId"] = parentID
            studioQuery["parentId"] = parentID
            yearQuery["parentId"] = parentID
        }
        async let genreResponse: ItemsResponse = libraryRequest(
            path: "Genres",
            query: genreQuery
        )
        async let studioResponse: ItemsResponse = libraryRequest(
            path: "Studios",
            query: studioQuery
        )
        async let yearResponse: ItemsResponse = libraryRequest(
            path: "Years",
            query: yearQuery
        )
        let genres = try await genreResponse.items.map(\.name)
        let studios = try await studioResponse.items.map(\.name)
        let years = try await yearResponse.items.compactMap { Int($0.name) }
        return LibraryFilterOptions(genres: genres, studios: studios, years: years)
    }

    /// Where someone stopped, on whichever device they watched last.
    public func position(of itemID: String) async throws -> Int64? {
        let userData: UserData = try await request(path: "UserItems/\(itemID)/UserData", query: ["userId": session.userID])
        return userData.playbackPositionTicks
    }

    public func item(id: String) async throws -> JellyfinItem {
        try await libraryRequest(
            path: "Items/\(id)",
            query: [
                "userId": session.userID,
                "fields": "Overview,Genres,Studios,People,ProductionYear"
            ],
            orElse: { $0[id] }
        )
    }

    public func similarItems(to itemID: String, limit: Int = 12) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await libraryRequest(
            path: "Items/\(itemID)/Similar",
            query: [
                "userId": session.userID,
                "limit": String(limit),
                "fields": "Overview,ProductionYear,ImageTags"
            ],
            // A page is fine without them.
            orElse: { _ in ItemsResponse(items: [], totalRecordCount: 0) }
        )
        return result.items
    }

    /// Videos that come with a title, trailers first. Few titles have any, and a page is complete without them,
    /// so a problem here only leaves them out.
    public func extras(for itemID: String) async -> [JellyfinItem] {
        async let trailers = videos(at: "Items/\(itemID)/LocalTrailers")
        async let features = videos(at: "Items/\(itemID)/SpecialFeatures")
        let found = await trailers + features
        // Music for menus and test clips aren't for watching.
        return found.filter { $0.isPlayable && !["ThemeSong", "ThemeVideo", "Sample"].contains($0.extraType) }
    }

    private func videos(at path: String) async -> [JellyfinItem] {
        do {
            return try await libraryRequest(path: path, query: ["userId": session.userID])
        } catch {
            Diagnostics.record("Loading extras", in: .network, error: error)
            return []
        }
    }

    public func seasons(for seriesID: String) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await libraryRequest(
            path: "Shows/\(seriesID)/Seasons",
            query: [
                "userId": session.userID,
                "enableUserData": "true",
                "fields": "Overview,ProductionYear,ImageTags"
            ],
            orElse: { Self.seasons(of: seriesID, in: $0) }
        )
        return result.items
    }

    public func setPlayed(_ isPlayed: Bool, for itemID: String) async throws -> UserData {
        try await updateUserState(
            path: "UserPlayedItems/\(itemID)",
            method: isPlayed ? "POST" : "DELETE"
        )
    }

    public func setFavorite(_ isFavorite: Bool, for itemID: String) async throws -> UserData {
        try await updateUserState(
            path: "UserFavoriteItems/\(itemID)",
            method: isFavorite ? "POST" : "DELETE"
        )
    }

    /// Clears where playback stopped, which takes the item out of Continue Watching on every device.
    /// The server has no other way to hide it.
    public func forgetPosition(of itemID: String) async throws -> UserData {
        try await mutation(
            path: "UserItems/\(itemID)/UserData",
            query: ["userId": session.userID],
            body: PositionUpdate(positionTicks: 0)
        )
    }

    private func updateUserState(path: String, method: String) async throws -> UserData {
        var request = authenticatedRequest(path: path, query: ["userId": session.userID])
        request.httpMethod = method
        return try await Self.perform(request, with: urlSession)
    }

    private struct PositionUpdate: Encodable {
        let positionTicks: Int64

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: PositionKeys.self)
            try container.encode(positionTicks, forKey: .positionTicks)
        }
    }

    private enum PositionKeys: String, CodingKey {
        case positionTicks = "PlaybackPositionTicks"
    }
}
