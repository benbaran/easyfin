import Foundation

/// Finding subtitles that the library lacks.
extension JellyfinClient {
    /// Whether this person may add subtitles to the library.
    public func canAddSubtitles() async throws -> Bool {
        let user: UserPermissions = try await request(path: "Users/Me", query: [:])
        return user.canAddSubtitles
    }

    /// - Parameter language: A three-letter code.
    /// - Returns: The most promising subtitles first.
    public func subtitleMatches(for itemID: String, language: String) async throws -> [SubtitleMatch] {
        let matches: [SubtitleMatch] = try await request(
            path: "Items/\(itemID)/RemoteSearch/Subtitles/\(language)",
            query: [:]
        )
        return SubtitleMatch.ranked(matches)
    }

    /// The server saves the subtitles next to the video, for everyone. They appear a few seconds later.
    public func addSubtitles(_ match: SubtitleMatch, to itemID: String) async throws {
        var request = authenticatedRequest(path: "Items/\(itemID)/RemoteSearch/Subtitles/\(match.id)", query: [:])
        request.httpMethod = "POST"
        try await Self.performRequest(request, with: urlSession)
    }
}
