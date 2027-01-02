import Foundation

/// A video saved on this device, or on its way there.
public struct DownloadRecord: Codable, Equatable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable {
        case waiting
        case downloading
        case paused
        case failed
        case finished
    }

    /// Different people can download the same title, and see it only in their own profile.
    public let id: String
    public let userID: String
    public private(set) var item: JellyfinItem
    public var state = State.waiting
    public var receivedBytes: Int64 = 0
    /// The server only estimates this for a video it converts.
    public var expectedBytes: Int64?
    public var mediaSourceID: String?
    /// The spoken language someone picked for it.
    public var audioLanguage: String?
    /// Whether it's an original file with sound that Apple's player may not find.
    public var mayBeSilent: Bool?
    /// Whether the original turned out to be silent here. The library makes new sound for it then.
    public var makesNewSound: Bool?
    /// How many seconds the video should have, when the server converts it and a missing end would go unnoticed.
    public var expectedSeconds: Double?
    /// Where it comes from. The system can only continue a download from the same place.
    public var address: URL?
    public var subtitles: [DownloadedSubtitles] = []
    public var chapters: [PlaybackChapter] = []
    public var segments: [PlaybackSegment] = []

    public init(item: JellyfinItem, userID: String, audioLanguage: String? = nil) {
        self.audioLanguage = audioLanguage
        id = Self.identifier(itemID: item.id, userID: userID)
        self.item = item
        self.userID = userID
    }

    public static func identifier(itemID: String, userID: String) -> String {
        "\(userID)-\(itemID)"
    }

    /// Between 0 and 1, or `nil` before it's known.
    public var progress: Double? {
        if state == .finished { return 1 }
        guard let expectedBytes, expectedBytes > 0 else { return nil }
        // An estimate can be too low, and only a finished download is complete.
        return min(Double(receivedBytes) / Double(expectedBytes), 0.99)
    }

    /// Remembers where someone stopped. Most of the way through counts as watched, as it does on the server.
    public mutating func stop(at seconds: Double) {
        let ticks = Ticks.count(in: seconds)
        let length = item.runTimeTicks ?? 0
        let isPlayed = length > 0 && Double(ticks) >= Double(length) * 0.9
        update(UserData(
            playbackPositionTicks: isPlayed ? 0 : ticks,
            played: isPlayed || item.userData?.played == true,
            playedPercentage: length > 0 && !isPlayed ? Double(ticks) / Double(length) * 100 : 0,
            isFavorite: item.userData?.isFavorite
        ))
    }

    public mutating func update(_ userData: UserData) {
        item = item.copy(userData: userData)
    }
}

public struct DownloadedSubtitles: Codable, Equatable, Sendable {
    public let index: Int
    public let name: String
    public let language: String?

    public init(track: PlaybackTrack) {
        index = track.index
        name = track.name
        language = track.language
    }

    public var track: PlaybackTrack {
        PlaybackTrack(index: index, name: name, isDefault: false, language: language, isText: true)
    }
}

/// Keeps the downloaded files and the list of them. Each video has its own folder.
public final class DownloadStore: Sendable {
    public let root: URL
    /// Pieces arrive on the system's own thread.
    let piecesLock = NSLock()

    public init(root: URL) {
        self.root = root
    }

    /// Outside the folders that the system may empty.
    public static var standard: DownloadStore {
        DownloadStore(root: URL.applicationSupportDirectory.appending(path: "Downloads", directoryHint: .isDirectory))
    }

    /// Fails only while the list can't be read, such as before the device is first unlocked. Saving an empty list then
    /// would lose every download.
    public func load() throws -> [DownloadRecord] {
        guard FileManager.default.fileExists(atPath: listURL.path) else { return [] }
        let data = try Data(contentsOf: listURL)
        // One damaged entry shouldn't take the others with it.
        let entries = Diagnostics.attempt("Reading downloads", in: .storage) {
            try JSONDecoder().decode([ReadableRecord].self, from: data)
        }
        return entries?.compactMap(\.record) ?? []
    }

    private struct ReadableRecord: Decodable {
        let record: DownloadRecord?

        init(from decoder: Decoder) throws {
            record = try? DownloadRecord(from: decoder)
        }
    }

    /// Frees the space of videos that aren't in the list, which nobody could see or remove.
    public func removeStrays(keeping ids: Set<String>) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for folder in folders where !ids.contains(folder.lastPathComponent) {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            remove(folder.lastPathComponent)
        }
    }

    public func save(_ records: [DownloadRecord]) {
        Diagnostics.attempt("Saving downloads", in: .storage) {
            try createFolder(root)
            try JSONEncoder().encode(records).write(to: listURL, options: .atomic)
        }
    }

    public func videoURL(for id: String) -> URL { folder(for: id).appending(path: "video.mp4") }
    public func pictureURL(for id: String) -> URL { folder(for: id).appending(path: "picture") }
    /// What the system needs to continue a paused download.
    public func resumeURL(for id: String) -> URL { folder(for: id).appending(path: "resume") }
    public func subtitlesURL(for id: String, index: Int) -> URL { folder(for: id).appending(path: "subtitles-\(index).vtt") }

    /// Puts a finished file where the app plays it from.
    public func keep(_ file: URL, for id: String) throws {
        try createFolder(folder(for: id))
        let destination = videoURL(for: id)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
        try MovieFile.useApplePictureLabel(in: destination)
    }

    public func write(_ data: Data, to url: URL) {
        Diagnostics.attempt("Saving part of a download", in: .storage) {
            try createFolder(url.deletingLastPathComponent())
            try data.write(to: url, options: .atomic)
        }
    }

    public func discardResumeData(for id: String) {
        try? FileManager.default.removeItem(at: resumeURL(for: id))
    }

    public func removeVideo(for id: String) {
        try? FileManager.default.removeItem(at: videoURL(for: id))
    }

    public func remove(_ id: String) {
        guard FileManager.default.fileExists(atPath: folder(for: id).path) else { return }
        Diagnostics.attempt("Removing a download", in: .storage) {
            try FileManager.default.removeItem(at: folder(for: id))
        }
    }

    public func hasVideo(for id: String) -> Bool {
        FileManager.default.fileExists(atPath: videoURL(for: id).path)
    }

    public func videoSize(for id: String) -> Int64 {
        let values = try? videoURL(for: id).resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private var listURL: URL { root.appending(path: "downloads.json") }

    func folder(for id: String) -> URL {
        root.appending(path: id, directoryHint: .isDirectory)
    }

    private func createFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Videos can be downloaded again, so they'd only fill someone's backup.
        var folder = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
}

/// Corrects files that a server repackaged.
public enum MovieFile {
    /// Servers label HEVC pictures "hev1" when they repackage a video. Apple's player only shows ones labeled "hvc1",
    /// although the contents are the same, and would play the sound over a black screen.
    public static func useApplePictureLabel(in url: URL) throws {
        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        guard let header = try movieHeader(in: file) else { return }
        for (label, appleLabel) in [("hev1", "hvc1"), ("dvhe", "dvh1")] {
            // The label comes after the entry's size, inside the list of formats.
            var start = header.data.startIndex
            while let list = header.data.range(of: Data("stsd".utf8), in: start..<header.data.endIndex) {
                start = list.upperBound
                let position = list.upperBound + 12
                guard position + 4 <= header.data.endIndex else { break }
                guard header.data[position..<position + 4] == Data(label.utf8) else { continue }
                try file.seek(toOffset: header.offset + UInt64(position))
                try file.write(contentsOf: Data(appleLabel.utf8))
            }
        }
    }

    private static func movieHeader(in file: FileHandle) throws -> (offset: UInt64, data: Data)? {
        var offset: UInt64 = 0
        while true {
            try file.seek(toOffset: offset)
            guard let box = try file.read(upToCount: 16), box.count >= 8 else { return nil }
            var size = box.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            if size == 1, box.count == 16 {
                size = box.suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            }
            if box[4..<8] == Data("moov".utf8) {
                // A header is a few megabytes at most. Anything else isn't one.
                guard size > 8, size < 100_000_000 else { return nil }
                try file.seek(toOffset: offset)
                return try file.read(upToCount: Int(size)).map { (offset, $0) }
            }
            guard size >= 8 else { return nil }
            offset += size
        }
    }
}
