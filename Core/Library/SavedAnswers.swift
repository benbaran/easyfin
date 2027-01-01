import Foundation

/// What the library said last about its titles, so people can look around while it can't be reached. Separate for each profile.
public actor SavedAnswers {
    public static let shared = SavedAnswers(
        directory: URL.cachesDirectory.appending(path: "Library", directoryHint: .isDirectory)
    )

    private var files: FileCache
    /// Changes when answers are removed, so one that arrives later isn't saved again.
    private var removals = RequestGeneration()

    public init(directory: URL, diskLimit: Int = 100_000_000) {
        files = FileCache(directory: directory, limit: diskLimit)
    }

    /// Ask for this before the library, and pass it on with the answer.
    var removal: UInt64 { removals.current }

    /// - Parameter age: How old it may be. `nil` for any age.
    func answer(to question: String, profileID: String, noOlderThan age: TimeInterval? = nil) -> Data? {
        let file = files.file(for: question, profileID: profileID)
        if let age {
            // Every save makes a new file, and using one only changes its other date.
            guard let saved = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  saved.timeIntervalSinceNow > -age else { return nil }
        }
        return files.data(in: file)
    }

    func keep(_ answer: Data, to question: String, profileID: String, since removal: UInt64) {
        guard removals.isCurrent(removal) else { return }
        files.save(answer, to: files.file(for: question, profileID: profileID))
    }

    public func removeAll() {
        _ = removals.begin()
        files.removeAll()
    }

    public func removeAnswers(forProfile profileID: String) {
        _ = removals.begin()
        files.removeFiles(forProfile: profileID)
    }
}
