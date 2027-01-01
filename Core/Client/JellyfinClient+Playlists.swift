import Foundation

/// Playlists, and what is in them.
extension JellyfinClient {
    public func playlists(limit: Int = 1_000) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await libraryRequest(
            path: "Items",
            query: [
                "userId": session.userID,
                "includeItemTypes": "Playlist",
                "recursive": "true",
                "sortBy": "SortName",
                "sortOrder": "Ascending",
                "limit": String(limit),
                "fields": "Overview,ImageTags",
                "enableUserData": "true"
            ]
        )
        return result.items
    }

    public func playlistItems(_ playlistID: String) async throws -> [JellyfinItem] {
        let result: ItemsResponse = try await libraryRequest(
            path: "Playlists/\(playlistID)/Items",
            query: [
                "userId": session.userID,
                "fields": "Overview,ProductionYear,ImageTags,BackdropImageTags",
                "enableImages": "true",
                "enableUserData": "true"
            ]
        )
        return result.items
    }

    public func createPlaylist(name: String, itemIDs: [String] = []) async throws -> String {
        let result: PlaylistCreationResult = try await mutation(
            path: "Playlists",
            body: CreatePlaylistRequest(
                name: name,
                ids: itemIDs,
                userID: session.userID,
                mediaType: nil
            )
        )
        return result.id
    }

    public func renamePlaylist(_ playlistID: String, name: String) async throws {
        try await performMutation(
            path: "Playlists/\(playlistID)",
            body: UpdatePlaylistRequest(name: name)
        )
    }

    public func deletePlaylist(_ playlistID: String) async throws {
        try await delete(path: "Items/\(playlistID)")
    }

    public func add(_ itemIDs: [String], toPlaylist playlistID: String) async throws {
        guard !itemIDs.isEmpty else { return }
        var request = authenticatedRequest(
            path: "Playlists/\(playlistID)/Items",
            query: [
                "ids": itemIDs.joined(separator: ","),
                "userId": session.userID
            ]
        )
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }

    public func remove(_ entryIDs: [String], fromPlaylist playlistID: String) async throws {
        guard !entryIDs.isEmpty else { return }
        var request = authenticatedRequest(
            path: "Playlists/\(playlistID)/Items",
            query: ["entryIds": entryIDs.joined(separator: ",")]
        )
        request.httpMethod = "DELETE"
        try await Self.performRequest(request, with: urlSession)
    }

    public func movePlaylistEntry(
        _ entryID: String,
        in playlistID: String,
        to index: Int
    ) async throws {
        var request = authenticatedRequest(
            path: "Playlists/\(playlistID)/Items/\(entryID)/Move/\(index)",
            query: [:]
        )
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }

    private struct CreatePlaylistRequest: Encodable {
        let name: String
        let ids: [String]
        let userID: String
        let mediaType: String?

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CreatePlaylistKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(ids, forKey: .ids)
            try container.encode(userID, forKey: .userID)
            try container.encodeIfPresent(mediaType, forKey: .mediaType)
        }
    }

    private struct UpdatePlaylistRequest: Encodable {
        let name: String

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: UpdatePlaylistKeys.self)
            try container.encode(name, forKey: .name)
        }
    }

    private struct PlaylistCreationResult: Decodable {
        let id: String

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: PlaylistCreationKeys.self)
            id = try container.decode(String.self, forKey: .id)
        }
    }

    private enum CreatePlaylistKeys: String, CodingKey {
        case name = "Name"
        case ids = "Ids"
        case userID = "UserId"
        case mediaType = "MediaType"
    }

    private enum UpdatePlaylistKeys: String, CodingKey {
        case name = "Name"
    }

    private enum PlaylistCreationKeys: String, CodingKey {
        case id = "Id"
    }
}
