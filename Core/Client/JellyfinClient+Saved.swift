import Foundation

/// Questions about the library's titles, whose answers are kept for when it can't be reached.
extension JellyfinClient {
    enum AnswerSource: Equatable, Sendable {
        case library
        /// Only what the library said before. It's never asked.
        case saved
        /// What the library said before, unless that's too old.
        case savedWithin(TimeInterval)
    }

    /// Answers the same questions about titles with what the library said last, without asking it.
    public var recalling: JellyfinClient { answering(from: .saved) }

    /// Only asks the library what it wasn't asked lately.
    public func reusingAnswers(for age: TimeInterval) -> JellyfinClient { answering(from: .savedWithin(age)) }

    /// - Parameter known: The answer according to every title in other answers, for a question that nobody asked before.
    func libraryRequest<Answer: Decodable>(
        path: String,
        query: [String: String],
        orElse known: (([String: JellyfinItem]) -> Answer?)? = nil
    ) async throws -> Answer {
        let question = Self.question(path: path, query: query)
        let profileID = SavedProfile.identifier(for: session)
        switch answerSource {
        case .library:
            break
        case .saved:
            guard let data = await savedAnswers?.answer(to: question, profileID: profileID) else {
                if let known, let answer = known(await savedTitles()) { return answer }
                throw JellyfinClientError.notConnected
            }
            return try JSONDecoder().decode(Answer.self, from: data)
        case .savedWithin(let age):
            if let data = await savedAnswers?.answer(to: question, profileID: profileID, noOlderThan: age),
               let answer = try? JSONDecoder().decode(Answer.self, from: data) {
                return answer
            }
        }
        let removal = await savedAnswers?.removal
        let request = authenticatedRequest(path: path, query: query)
        let data = try await Self.validatedData(for: request, with: urlSession)
        let answer: Answer = try Self.decode(data, from: request)
        if let savedAnswers, let removal {
            await savedAnswers.keep(data, to: question, profileID: profileID, since: removal)
        }
        return answer
    }

    private func savedTitles() async -> [String: JellyfinItem] {
        await savedAnswers?.titles(forProfile: SavedProfile.identifier(for: session)) ?? [:]
    }

    /// Without the server's address, which changes between home and elsewhere.
    private static func question(path: String, query: [String: String]) -> String {
        ([path] + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }).joined(separator: "&")
    }
}

// MARK: - Without the library

extension JellyfinClient {
    /// Looks for names in everything that was saved, the ones that begin with the term first.
    func savedPage(searchTerm: String, itemTypes: [String], startIndex: Int, limit: Int) async throws -> ItemsResponse {
        let found = await savedTitles().values.filter { title in
            itemTypes.contains(title.type ?? "") && title.name.localizedStandardContains(searchTerm)
        }
        guard !found.isEmpty else { throw JellyfinClientError.notConnected }
        func begins(_ title: JellyfinItem) -> Bool {
            title.name.range(of: searchTerm, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
        return Self.page(of: found.sorted {
            begins($0) != begins($1) ? begins($0) : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }, startIndex: startIndex, limit: limit)
    }

    /// The episodes of a season, or the titles someone is in.
    static func known(
        in titles: [String: JellyfinItem], parentID: String?, personID: String?, itemTypes: [String]
    ) -> [JellyfinItem] {
        if let personID {
            return titles.values.filter { title in
                itemTypes.contains(title.type ?? "") && title.people?.contains { $0.id == personID } == true
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } else if let parentID, let season = titles[parentID], season.type == "Season", let seriesID = season.seriesID {
            return episodes(of: seriesID, in: titles).filter { $0.parentIndexNumber == season.indexNumber }
        }
        return []
    }

    static func seasons(of seriesID: String, in titles: [String: JellyfinItem]) -> ItemsResponse? {
        let seasons = titles.values.filter { $0.type == "Season" && $0.seriesID == seriesID }
            .sorted { ($0.indexNumber ?? .max) < ($1.indexNumber ?? .max) }
        return seasons.isEmpty ? nil : ItemsResponse(items: seasons, totalRecordCount: seasons.count)
    }

    /// The first episode that wasn't watched, or else the first one.
    static func episodeToPlay(of seriesID: String, in titles: [String: JellyfinItem]) -> ItemsResponse? {
        // Specials aren't where a show begins.
        let episodes = episodes(of: seriesID, in: titles).filter { $0.parentIndexNumber != 0 }
        guard let next = episodes.first(where: { $0.userData?.played != true }) ?? episodes.first else { return nil }
        return ItemsResponse(items: [next], totalRecordCount: 1)
    }

    private static func episodes(of seriesID: String, in titles: [String: JellyfinItem]) -> [JellyfinItem] {
        func order(_ item: JellyfinItem) -> [Int] { [item.parentIndexNumber ?? .max, item.indexNumber ?? .max] }
        return titles.values.filter { $0.type == "Episode" && $0.seriesID == seriesID }
            .sorted { order($0).lexicographicallyPrecedes(order($1)) }
    }

    static func page(of items: [JellyfinItem], startIndex: Int, limit: Int) -> ItemsResponse {
        ItemsResponse(items: Array(items.dropFirst(startIndex).prefix(limit)), totalRecordCount: items.count)
    }
}

// MARK: - Saving ahead

/// What the pages of many titles show, in as few questions as possible.
public enum TitleDetails: CaseIterable, Sendable {
    /// Movies and shows with their casts.
    case titles
    /// The seasons and episodes of every show.
    case episodes

    fileprivate var itemTypes: [String] { self == .titles ? ["Movie", "Series"] : ["Season", "Episode"] }
    fileprivate var fields: String { self == .titles ? "Overview,Genres,Studios,People" : "Overview" }
    /// The server looks up every person one by one.
    fileprivate var pageSize: Int { self == .titles ? 100 : 200 }
}

extension JellyfinClient {
    /// A page shows about as many, and some films list hundreds.
    private static let savedPeople = 15

    /// Saves details of titles that nobody opened yet, unless that happened lately.
    /// - Returns: Where the rest begins, or `nil` if there's nothing more.
    public func save(
        _ details: TitleDetails, ofLibrary libraryID: String, startIndex: Int, noOlderThan age: TimeInterval
    ) async throws -> Int? {
        guard let savedAnswers else { return nil }
        let profileID = SavedProfile.identifier(for: session)
        let question = "\(libraryID)&\(details)&\(startIndex)"
        func rest(after page: ItemsResponse) -> Int? {
            let next = startIndex + page.items.count
            return page.items.isEmpty || next >= page.totalRecordCount ? nil : next
        }
        if let data = await savedAnswers.answer(to: question, profileID: profileID, noOlderThan: age),
           let page = try? JSONDecoder().decode(ItemsResponse.self, from: data) {
            return rest(after: page)
        }
        let removal = await savedAnswers.removal
        let page: ItemsResponse = try await request(path: "Items", query: [
            "userId": session.userID,
            "parentId": libraryID,
            "recursive": "true",
            "includeItemTypes": details.itemTypes.joined(separator: ","),
            "fields": details.fields,
            "sortBy": "SortName",
            "startIndex": String(startIndex),
            "limit": String(details.pageSize)
        ])
        let items = page.items.map { item in
            var item = item
            item.people = item.people.map { Array($0.prefix(Self.savedPeople)) }
            return item
        }
        let data = try JSONEncoder().encode(ItemsResponse(items: items, totalRecordCount: page.totalRecordCount))
        await savedAnswers.keep(data, to: question, profileID: profileID, since: removal)
        return rest(after: page)
    }
}
