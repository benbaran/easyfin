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

    func libraryRequest<Answer: Decodable>(path: String, query: [String: String]) async throws -> Answer {
        let question = Self.question(path: path, query: query)
        let profileID = SavedProfile.identifier(for: session)
        switch answerSource {
        case .library:
            break
        case .saved:
            guard let data = await savedAnswers?.answer(to: question, profileID: profileID) else {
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

    /// Without the server's address, which changes between home and elsewhere.
    private static func question(path: String, query: [String: String]) -> String {
        ([path] + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }).joined(separator: "&")
    }
}
