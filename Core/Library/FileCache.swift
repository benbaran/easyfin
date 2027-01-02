import CryptoKit
import Foundation

/// A folder of saved files for each profile. When it gets too large, the files that weren't used for longest go first.
///
/// Meant for the Caches folder, which is left out of backups and can be emptied by the system.
struct FileCache {
    private let directory: URL
    private let limit: Int
    private var size: Int?

    init(directory: URL, limit: Int) {
        self.directory = directory
        self.limit = limit
    }

    func file(for key: String, profileID: String) -> URL {
        folder(for: profileID).appending(path: Self.fileName(for: key))
    }

    func data(in file: URL) -> Data? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        keepLonger(file)
        return data
    }

    /// Every file of a profile with the time it was saved, the oldest first.
    func files(forProfile profileID: String) -> [(file: URL, saved: Date)] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: folder(for: profileID), includingPropertiesForKeys: [.creationDateKey]
        )
        return (files ?? []).map { ($0, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
            .sorted { $0.saved < $1.saved }
    }

    func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

    /// Files that were used recently are the last to be removed. The system may refuse, which changes little.
    func keepLonger(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
    }

    /// A full disk only means that it downloads again next time.
    mutating func save(_ data: Data, to file: URL) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let currentSize = size ?? savedFiles().reduce(0) { $0 + $1.size }
            let replaced = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            try data.write(to: file, options: .atomic)
            size = currentSize - replaced + data.count
        } catch {
            Diagnostics.record("Saving a picture or page", in: .storage, error: error)
            size = nil
        }
        if let size, size > limit {
            trim()
        }
    }

    mutating func removeAll() {
        remove(directory)
    }

    mutating func removeFiles(forProfile profileID: String) {
        remove(folder(for: profileID))
    }

    private mutating func remove(_ folder: URL) {
        size = nil
        guard exists(folder) else { return }
        Diagnostics.attempt("Removing saved pictures or pages", in: .storage) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private mutating func trim() {
        var kept = 0
        for file in savedFiles().sorted(by: { $0.lastUse > $1.lastUse }) {
            if kept + file.size <= limit / 2 {
                kept += file.size
            } else {
                Diagnostics.attempt("Removing an old picture or page", in: .storage) { try FileManager.default.removeItem(at: file.url) }
            }
        }
        size = kept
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
            return SavedFile(url: url, size: values?.fileSize ?? 0, lastUse: values?.contentModificationDate ?? .distantPast)
        }
    }

    private func folder(for profileID: String) -> URL {
        directory.appending(path: Self.fileName(for: profileID), directoryHint: .isDirectory)
    }

    /// Hashed so server addresses and item names never appear in file names.
    private static func fileName(for value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
