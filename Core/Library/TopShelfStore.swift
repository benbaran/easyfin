import Foundation
#if canImport(TVServices)
import TVServices
#endif
#if os(iOS)
import WidgetKit
#endif

public struct TopShelfEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let imageFileName: String?
    /// How much of it was watched, from 0 to 1. Older versions didn't save it.
    public let progress: Double?

    public init(id: String, title: String, subtitle: String?, imageFileName: String?, progress: Double? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.imageFileName = imageFileName
        self.progress = progress
    }
}

public struct TopShelfSnapshot: Codable, Equatable, Sendable {
    public let profileID: String
    public let continueWatching: [TopShelfEntry]
    public let nextUp: [TopShelfEntry]
    /// Shown when there is nothing to continue. Older versions didn't save it.
    public let recentlyAdded: [TopShelfEntry]?

    public init(
        profileID: String,
        continueWatching: [TopShelfEntry],
        nextUp: [TopShelfEntry],
        recentlyAdded: [TopShelfEntry]? = nil
    ) {
        self.profileID = profileID
        self.continueWatching = continueWatching
        self.nextUp = nextUp
        self.recentlyAdded = recentlyAdded
    }

    /// For a small space: what someone started, then the next episodes, or else what's new.
    public var mostUseful: [TopShelfEntry] {
        let started = continueWatching + nextUp
        return started.isEmpty ? recentlyAdded ?? [] : started
    }
}

public enum TopShelfDeepLink {
    public static func playbackURL(profileID: String, itemID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "easyfin"
        components.host = "play"
        components.path = "/\(itemID)"
        components.queryItems = [URLQueryItem(name: "profile", value: profileID)]
        return components.url
    }

    public static func parse(_ url: URL) -> (profileID: String, itemID: String)? {
        guard url.scheme == "easyfin",
              url.host == "play",
              let profileID = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "profile" })?
                .value else {
            return nil
        }
        let itemID = String(url.path.dropFirst()).removingPercentEncoding
            ?? String(url.path.dropFirst())
        guard !itemID.isEmpty else { return nil }
        return (profileID, itemID)
    }
}

/// What the app shares with the top of the Apple TV Home Screen, and with the widget on iPhone and iPad.
public final class TopShelfStore: @unchecked Sendable {
    public static let appGroupIdentifier = "group.io.github.benbaran.easyfin"

    private let defaults: UserDefaults
    private let imageDirectory: URL?
    private let snapshotKey = "easyfin.topShelf.snapshot.v1"

    public init() {
        defaults = UserDefaults(suiteName: Self.appGroupIdentifier) ?? .standard
        imageDirectory = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier)?
            .appendingPathComponent("TopShelfImages", isDirectory: true)
    }

    init(defaults: UserDefaults, imageDirectory: URL?) {
        self.defaults = defaults
        self.imageDirectory = imageDirectory
    }

    public func save(_ snapshot: TopShelfSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
        removeUnusedImages(keeping: snapshot.continueWatching + snapshot.nextUp + (snapshot.recentlyAdded ?? []))
        showChanges()
    }

    public func load() -> TopShelfSnapshot? {
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(TopShelfSnapshot.self, from: data)
    }

    public func clear() {
        defaults.removeObject(forKey: snapshotKey)
        if let imageDirectory, FileManager.default.fileExists(atPath: imageDirectory.path) {
            Diagnostics.attempt("Removing Top Shelf pictures", in: .storage) {
                try FileManager.default.removeItem(at: imageDirectory)
            }
        }
        showChanges()
    }

    public func cacheImage(_ data: Data, for itemID: String) -> String? {
        guard let imageDirectory else { return nil }
        let fileName = "\(fileSafeID(itemID)).jpg"
        let destination = imageDirectory.appendingPathComponent(fileName)
        return Diagnostics.attempt("Saving a Top Shelf picture", in: .storage) {
            try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
            return fileName
        }
    }

    public func imageURL(for entry: TopShelfEntry) -> URL? {
        guard let imageFileName = entry.imageFileName else { return nil }
        return imageDirectory?.appendingPathComponent(imageFileName)
    }

    private func showChanges() {
#if canImport(TVServices)
        TVTopShelfContentProvider.topShelfContentDidChange()
#elseif os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
#endif
    }

    private func removeUnusedImages(keeping entries: [TopShelfEntry]) {
        guard let imageDirectory else { return }
        let keep = Set(entries.compactMap(\.imageFileName))
        let files = (try? FileManager.default.contentsOfDirectory(
            at: imageDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        for file in files where !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func fileSafeID(_ value: String) -> String {
        Data(value.utf8).map { String(format: "%02x", $0) }.joined()
    }
}
