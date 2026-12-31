import CryptoKit
import Foundation

/// What Home showed last, so it appears right away the next time.
public struct SavedHome: Codable, Equatable, Sendable {
    public struct Row: Codable, Equatable, Sendable {
        public let library: JellyfinItem
        public let items: [JellyfinItem]

        public init(library: JellyfinItem, items: [JellyfinItem]) {
            self.library = library
            self.items = items
        }
    }

    public let libraries: [JellyfinItem]
    public let resumeItems: [JellyfinItem]
    public let nextUpItems: [JellyfinItem]
    public let recentlyAdded: [Row]
    public let recommendedItems: [JellyfinItem]
    public let featuredCollections: [JellyfinItem]

    public init(
        libraries: [JellyfinItem],
        resumeItems: [JellyfinItem],
        nextUpItems: [JellyfinItem],
        recentlyAdded: [Row],
        recommendedItems: [JellyfinItem],
        featuredCollections: [JellyfinItem]
    ) {
        self.libraries = libraries
        self.resumeItems = resumeItems
        self.nextUpItems = nextUpItems
        self.recentlyAdded = recentlyAdded
        self.recommendedItems = recommendedItems
        self.featuredCollections = featuredCollections
    }
}

/// Keeps the last Home of each profile in the Caches folder, which is left out of backups and can be emptied by the system.
public struct HomeStore: Sendable {
    public static let standard = HomeStore(directory: URL.cachesDirectory.appending(path: "Home", directoryHint: .isDirectory))

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func home(forProfile profileID: String) -> SavedHome? {
        guard let data = try? Data(contentsOf: file(for: profileID)) else { return nil }
        // Another version of the app may have saved something else. The library has all of it anyway.
        return try? JSONDecoder().decode(SavedHome.self, from: data)
    }

    public func save(_ home: SavedHome, forProfile profileID: String) {
        Diagnostics.attempt("Saving Home", in: .storage) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(home).write(to: file(for: profileID), options: .atomic)
        }
    }

    public func removeHome(forProfile profileID: String) {
        remove(file(for: profileID))
    }

    public func removeAll() {
        remove(directory)
    }

    private func remove(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        Diagnostics.attempt("Removing the saved Home", in: .storage) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Hashed so server addresses never appear in file names.
    private func file(for profileID: String) -> URL {
        let name = SHA256.hash(data: Data(profileID.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(name).json")
    }
}
