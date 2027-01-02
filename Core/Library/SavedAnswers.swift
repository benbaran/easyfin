import Foundation

/// What the library said last about its titles, so people can look around while it can't be reached. Separate for each profile.
public actor SavedAnswers {
    public static let shared = SavedAnswers(
        directory: URL.cachesDirectory.appending(path: "Library", directoryHint: .isDirectory)
    )

    private var files: FileCache
    /// Changes when answers are removed, so one that arrives later isn't saved again.
    private var removals = RequestGeneration()
    /// The titles in each file, which takes a moment to read. Only for the profile that asked last.
    private var read: (profileID: String, files: [URL: (saved: Date, titles: [JellyfinItem])])?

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

    /// Every title in any of a profile's answers, by its identifier. The latest answer counts.
    func titles(forProfile profileID: String) -> [String: JellyfinItem] {
        let known = read?.profileID == profileID ? read?.files ?? [:] : [:]
        var found: [URL: (saved: Date, titles: [JellyfinItem])] = [:]
        var titles: [String: JellyfinItem] = [:]
        for (file, saved) in files.files(forProfile: profileID) {
            let latest = known[file].flatMap { $0.saved == saved ? $0.titles : nil } ?? Self.titles(in: file)
            found[file] = (saved, latest)
            for title in latest {
                titles[title.id] = title.filled(from: titles[title.id])
            }
        }
        read = (profileID, found)
        return titles
    }

    private static func titles(in file: URL) -> [JellyfinItem] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        return (try? decoder.decode(ItemsResponse.self, from: data).items)
            ?? (try? decoder.decode(JellyfinItem.self, from: data)).map { [$0] } ?? []
    }

    func keep(_ answer: Data, to question: String, profileID: String, since removal: UInt64) {
        guard removals.isCurrent(removal) else { return }
        files.save(answer, to: files.file(for: question, profileID: profileID))
    }

    public func removeAll() {
        _ = removals.begin()
        read = nil
        files.removeAll()
    }

    public func removeAnswers(forProfile profileID: String) {
        _ = removals.begin()
        read = nil
        files.removeFiles(forProfile: profileID)
    }
}
