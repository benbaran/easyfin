import CryptoKit
import Foundation
import ImageIO

/// Keeps pictures that were already downloaded, separately for each profile.
///
/// Files live in the Caches folder, which is left out of backups and can be emptied by the system.
public actor ArtworkCache {
    public static let shared = ArtworkCache(
        directory: URL.cachesDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
    )

    private let directory: URL
    private let diskLimit: Int
    private let memory = NSCache<NSString, NSData>()
    private var diskSize: Int?
    /// Changes when pictures are removed, so a download that finishes later isn't saved again.
    private var removals = RequestGeneration()

    init(directory: URL, memoryLimit: Int = 40_000_000, diskLimit: Int = 250_000_000) {
        self.directory = directory
        self.diskLimit = diskLimit
        memory.totalCostLimit = memoryLimit
    }

    /// Returns the saved picture, or downloads and saves it.
    /// - Parameter key: Must change whenever the picture does.
    func data(
        for key: String,
        profileID: String,
        download: @Sendable () async throws -> Data
    ) async throws -> Data {
        let file = folder(for: profileID).appending(path: Self.fileName(for: key))
        let memoryKey = file.path as NSString
        if let data = memory.object(forKey: memoryKey) {
            return data as Data
        }
        if let data = try? Data(contentsOf: file) {
            memory.setObject(data as NSData, forKey: memoryKey, cost: data.count)
            return data
        }

        let removal = removals.current
        let data = try await download()
        guard removals.isCurrent(removal), Self.isPicture(data) else { return data }
        memory.setObject(data as NSData, forKey: memoryKey, cost: data.count)
        save(data, to: file)
        return data
    }

    public func removeAll() {
        _ = removals.begin()
        memory.removeAllObjects()
        remove(directory)
        diskSize = nil
    }

    public func removePictures(forProfile profileID: String) {
        _ = removals.begin()
        memory.removeAllObjects()
        remove(folder(for: profileID))
        diskSize = nil
    }

    private func remove(_ folder: URL) {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        Diagnostics.attempt("Removing saved pictures", in: .storage) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    /// A full disk only means the picture downloads again next time.
    private func save(_ data: Data, to file: URL) {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let currentSize = diskSize ?? savedFiles().reduce(0) { $0 + $1.size }
            try data.write(to: file, options: .atomic)
            diskSize = currentSize + data.count
        } catch {
            Diagnostics.record("Saving a picture", in: .storage, error: error)
            diskSize = nil
        }
        if let diskSize, diskSize > diskLimit {
            trim()
        }
    }

    /// Makes room by removing pictures in no particular order; any that are needed download again.
    private func trim() {
        var size = 0
        for file in savedFiles() {
            if size + file.size <= diskLimit / 2 {
                size += file.size
            } else {
                Diagnostics.attempt("Removing an old picture", in: .storage) { try FileManager.default.removeItem(at: file.url) }
            }
        }
        diskSize = size
    }

    private func savedFiles() -> [(url: URL, size: Int)] {
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        return (files?.allObjects as? [URL] ?? []).compactMap { url in
            guard !url.hasDirectoryPath else { return nil }
            return (url, (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
    }

    private func folder(for profileID: String) -> URL {
        directory.appending(path: Self.fileName(for: profileID), directoryHint: .isDirectory)
    }

    /// Hashed so server addresses and item names never appear in file names.
    private static func fileName(for value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func isPicture(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }
}
