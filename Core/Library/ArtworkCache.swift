import Foundation
import ImageIO

/// Keeps pictures that were already downloaded, separately for each profile.
public actor ArtworkCache {
    public static let shared = ArtworkCache(
        directory: URL.cachesDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
    )

    private var files: FileCache
    private let memory = NSCache<NSString, NSData>()
    /// Pictures that someone is waiting to see.
    private var visibleDownloads = 0
    /// Changes when pictures are removed, so a download that finishes later isn't saved again.
    private var removals = RequestGeneration()

    init(directory: URL, memoryLimit: Int = 40_000_000, diskLimit: Int = 250_000_000) {
        files = FileCache(directory: directory, limit: diskLimit)
        memory.totalCostLimit = memoryLimit
    }

    /// Returns the saved picture, or downloads and saves it.
    /// - Parameter key: Must change whenever the picture does.
    func data(
        for key: String,
        profileID: String,
        download: @Sendable () async throws -> Data
    ) async throws -> Data {
        let file = files.file(for: key, profileID: profileID)
        let memoryKey = file.path as NSString
        if let data = memory.object(forKey: memoryKey) {
            return data as Data
        }
        if let data = files.data(in: file) {
            memory.setObject(data as NSData, forKey: memoryKey, cost: data.count)
            return data
        }

        let removal = removals.current
        visibleDownloads += 1
        defer { visibleDownloads -= 1 }
        let data = try await download()
        guard removals.isCurrent(removal), Self.isPicture(data) else { return data }
        memory.setObject(data as NSData, forKey: memoryKey, cost: data.count)
        files.save(data, to: file)
        return data
    }

    /// Saves a picture that nobody is waiting for yet, after every picture that someone is waiting for.
    func prepare(
        _ key: String,
        profileID: String,
        download: @Sendable () async throws -> Data
    ) async throws {
        let file = files.file(for: key, profileID: profileID)
        guard !files.exists(file) else {
            files.keepLonger(file)
            return
        }
        let removal = removals.current
        while visibleDownloads > 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        let data = try await download()
        guard removals.isCurrent(removal), Self.isPicture(data) else { return }
        files.save(data, to: file)
    }

    public func removeAll() {
        _ = removals.begin()
        memory.removeAllObjects()
        files.removeAll()
    }

    public func removePictures(forProfile profileID: String) {
        _ = removals.begin()
        memory.removeAllObjects()
        files.removeFiles(forProfile: profileID)
    }

    private static func isPicture(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }
}
