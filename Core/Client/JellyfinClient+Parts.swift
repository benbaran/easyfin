import Foundation

/// Titles that the library keeps in several files. The server plays, remembers, and counts each file by itself.
extension JellyfinClient {
    /// The files of a title in their order, or only the title if it's in one piece.
    /// - Parameter item: The title, or one of its files.
    public func parts(of item: JellyfinItem) async throws -> [JellyfinItem] {
        guard (item.partCount ?? 1) > 1 else { return [item] }
        // A list can be old, and where to go on depends on what was watched last.
        async let title = self.item(id: item.titleID)
        async let others = otherParts(of: item)
        return try await title.split(before: others)
    }

    /// How long all the files of a title take together.
    public func length(of title: JellyfinItem) async throws -> Int64 {
        try await otherParts(of: title).reduce(title.runTimeTicks ?? 0) { $0 + ($1.runTimeTicks ?? 0) }
    }

    private func otherParts(of item: JellyfinItem) async throws -> [JellyfinItem] {
        guard (item.partCount ?? 1) > 1 else { return [] }
        let others: ItemsResponse = try await libraryRequest(
            path: "Videos/\(item.titleID)/AdditionalParts", query: ["userId": session.userID]
        )
        return others.items
    }

    public func userData(of itemID: String) async throws -> UserData {
        try await request(path: "UserItems/\(itemID)/UserData", query: ["userId": session.userID])
    }

    /// Marks every file of a title.
    public func setPlayed(_ isPlayed: Bool, forAllOf title: JellyfinItem) async throws -> UserData {
        for part in try await otherParts(of: title) {
            _ = try await setPlayed(isPlayed, for: part.id)
        }
        return try await setPlayed(isPlayed, for: title.titleID)
    }

    public func forgetPosition(ofAllOf title: JellyfinItem) async throws -> UserData {
        for part in try await otherParts(of: title) {
            _ = try await forgetPosition(of: part.id)
        }
        return try await forgetPosition(of: title.titleID)
    }

    /// Corrects what the server thinks of the whole title, once it knows where someone stopped in one of its files.
    /// It counts the title as watched after the first file, and leaves it out of Continue Watching during the others.
    public func settle(_ file: JellyfinItem, stoppedAt ticks: Int64) async throws {
        guard let part = file.part else { return }
        let place = try await userData(of: file.id)
        let isDone = place.played == true && (place.playbackPositionTicks ?? 0) == 0 && ticks > (file.runTimeTicks ?? 0) / 2
        if part.isLast, isDone {
            _ = try await setPlayed(true, for: part.titleID)
        } else if part.number > 1 || isDone {
            let _: UserData = try await mutation(
                path: "UserItems/\(part.titleID)/UserData",
                query: ["userId": session.userID],
                body: UnfinishedTitle(positionTicks: max(part.firstTicks - VideoPart.endMargin, 1))
            )
        }
    }
}

private struct UnfinishedTitle: Encodable {
    let positionTicks: Int64
    let isPlayed = false

    enum CodingKeys: String, CodingKey {
        case positionTicks = "PlaybackPositionTicks"
        case isPlayed = "Played"
    }
}
