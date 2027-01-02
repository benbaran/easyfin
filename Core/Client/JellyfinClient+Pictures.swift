import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Posters, scenes, logos, and profile pictures.
extension JellyfinClient {
    public func imageURL(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) -> URL? {
        var components = URLComponents(
            url: session.address.appendingPathComponent("Items/\(item.titleID)/Images/\(type)"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "90")
        ]
        return components?.url
    }

    public func imageRequest(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) -> URLRequest? {
        guard let url = imageURL(for: item, type: type, maxWidth: maxWidth) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue(
            Self.authorizationHeader(token: session.accessToken, deviceID: ClientIdentity.deviceID),
            forHTTPHeaderField: Self.authorizationHeaderName
        )
        return request
    }

    public func imageData(
        for item: JellyfinItem,
        type: String = "Primary",
        maxWidth: Int = 600
    ) async throws -> Data {
        guard let request = imageRequest(for: item, type: type, maxWidth: maxWidth) else {
            throw JellyfinClientError.invalidServerURL
        }
        guard let artworkCache, let key = Self.artworkKey(for: item, type: type, maxWidth: maxWidth) else {
            return try await Self.validatedData(for: request, with: urlSession)
        }
        return try await artworkCache.data(
            for: key,
            profileID: SavedProfile.identifier(for: session)
        ) { [urlSession] in
            try await Self.validatedData(for: request, with: urlSession)
        }
    }

    /// The server gives a picture a new tag when it changes. Without one, a saved copy could be outdated.
    private static func artworkKey(for item: JellyfinItem, type: String, maxWidth: Int) -> String? {
        let tag = type == "Backdrop" ? item.backdropImageTags?.first : item.imageTags?[type]
        return tag.map { "\(item.titleID)|\(type)|\(maxWidth)|\($0)" }
    }

    /// Saves artwork before it's needed, so it can appear at once. Asks for nothing when it's already saved.
    /// - Parameter type: As for `artworkData`, or "Logo" for the drawn name.
    public func prepareArtwork(for item: JellyfinItem, type: String = "Primary", maxWidth: Int = 600) async throws {
        let source = type == "Logo" ? item.logoSource.map { ($0, type) } : Self.artwork(of: item, type: type)
        guard let (item, type) = source,
              let artworkCache,
              let key = Self.artworkKey(for: item, type: type, maxWidth: maxWidth),
              let request = imageRequest(for: item, type: type, maxWidth: maxWidth) else { return }
        try await artworkCache.prepare(key, profileID: SavedProfile.identifier(for: session)) { [preparationURLSession] in
            try await Self.validatedData(for: request, with: preparationURLSession)
        }
    }

    private static func artwork(of item: JellyfinItem, type: String) -> (item: JellyfinItem, type: String) {
        switch type {
        case "Wide": item.wideArtwork
        case "Backdrop": item.sceneArtwork
        default: (item.artworkSource, type)
        }
    }

    /// Loads an item's artwork: the album cover for songs, and the main picture for items without wide artwork.
    /// "Wide" chooses the best wide picture available, and "Backdrop" the best scene without a title.
    public func artworkData(
        for item: JellyfinItem,
        type: String = "Primary",
        maxWidth: Int = 600
    ) async throws -> Data {
        let (item, type) = Self.artwork(of: item, type: type)
        do {
            return try await imageData(for: item, type: type, maxWidth: maxWidth)
        } catch JellyfinClientError.requestFailed(404) where type != "Primary" {
            return try await imageData(for: item, maxWidth: maxWidth)
        }
    }

    /// The name of a movie or show, drawn the way it is on its poster.
    /// - Returns: `nil` when there isn't one.
    public func logoData(for item: JellyfinItem, maxWidth: Int = 800) async throws -> Data? {
        guard let source = item.logoSource else { return nil }
        return try await imageData(for: source, type: "Logo", maxWidth: maxWidth)
    }

    /// The picture someone chose for their profile.
    ///
    /// Servers show these before anyone signs in. Asking without the saved sign-in keeps it from another server that
    /// happens to have the same address on this network.
    public func profilePictureData() async throws -> Data {
        var request = authenticatedRequest(path: "UserImage", query: ["userId": session.userID])
        request.setValue(nil, forHTTPHeaderField: Self.authorizationHeaderName)
        return try await Self.validatedData(
            for: request,
            with: urlSession
        )
    }
}
