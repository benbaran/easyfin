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
    /// Pictures that someone is waiting to see.
    private var visibleDownloads = 0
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
            keepLonger(file)
            memory.setObject(data as NSData, forKey: memoryKey, cost: data.count)
            return data
        }

        let removal = removals.current
        visibleDownloads += 1
        defer { visibleDownloads -= 1 }
        let data = try await download()
        guard removals.isCurrent(removal), Self.isPicture(data) else { return data }
        memory.setObject(data as NSData, forKey: memoryKey, cost: data.count)
        save(data, to: file)
        return data
    }

    /// Saves a picture that nobody is waiting for yet, after every picture that someone is waiting for.
    func prepare(
        _ key: String,
        profileID: String,
        download: @Sendable () async throws -> Data
    ) async throws {
        let file = folder(for: profileID).appending(path: Self.fileName(for: key))
        guard !FileManager.default.fileExists(atPath: file.path) else {
            keepLonger(file)
            return
        }
        let removal = removals.current
        while visibleDownloads > 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        let data = try await download()
        guard removals.isCurrent(removal), Self.isPicture(data) else { return }
        save(data, to: file)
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

    /// Pictures that were used recently are the last to be removed. The system may refuse, which changes little.
    private func keepLonger(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
    }

    /// Makes room by removing the pictures that haven't been used for longest; any that are needed download again.
    private func trim() {
        var size = 0
        for file in savedFiles().sorted(by: { $0.lastUse > $1.lastUse }) {
            if size + file.size <= diskLimit / 2 {
                size += file.size
            } else {
                Diagnostics.attempt("Removing an old picture", in: .storage) { try FileManager.default.removeItem(at: file.url) }
            }
        }
        diskSize = size
    }

    private struct SavedFile {
        let url: URL
        let size: Int
        let lastUse: Date
    }

    private func savedFiles() -> [SavedFile] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys))
        return (files?.allObjects as? [URL] ?? []).compactMap { url in
            guard !url.hasDirectoryPath else { return nil }
            let values = try? url.resourceValues(forKeys: keys)
            return SavedFile(
                url: url,
                size: values?.fileSize ?? 0,
                lastUse: values?.contentModificationDate ?? .distantPast
            )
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
