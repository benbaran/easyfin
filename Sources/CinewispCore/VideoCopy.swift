import Foundation

/// The parts of a file, of which only the picture's size matters here.
struct VideoCopyStream: Codable, Hashable {
    let type: String?
    let width: Int?
    let height: Int?

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case width = "Width"
        case height = "Height"
    }
}

/// One of several files a library has for the same title, such as a large one and a small one.
public struct VideoCopy: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String?
    public let size: Int64?
    let runTimeTicks: Int64?
    let streams: [VideoCopyStream]?

    /// For sample content.
    public init(id: String, name: String?, size: Int64, runTimeTicks: Int64, width: Int, height: Int) {
        self.id = id
        self.name = name
        self.size = size
        self.runTimeTicks = runTimeTicks
        streams = [VideoCopyStream(type: "Video", width: width, height: height)]
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case size = "Size"
        case runTimeTicks = "RunTimeTicks"
        case streams = "MediaStreams"
    }

    private var pixels: Int {
        let picture = streams?.first { $0.type == "Video" }
        return (picture?.width ?? 0) * (picture?.height ?? 0)
    }

    /// Whether two files show the same version. An extended cut or a different edit runs longer or shorter.
    static func isSameLength(_ first: Int64?, _ second: Int64?) -> Bool {
        guard let first, let second, first > 0, second > 0 else { return true }
        return Double(abs(first - second)) <= Double(max(first, second)) * 0.01
    }
}

public extension VideoCopy {
    /// A copy with a name anyone understands.
    struct Choice: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
    }

    /// Names each copy of a title. The best picture comes first, and other versions of the title come last.
    /// - Returns: Nothing when there's only one copy, because then there's nothing to choose.
    static func choices(for item: JellyfinItem) -> [Choice] {
        guard let copies = item.copies, copies.count > 1, item.type != "Audio" else { return [] }
        let main = copies.first { $0.id == item.id } ?? copies[0]
        let sameLength = copies.filter { isSameLength($0.runTimeTicks, main.runTimeTicks) }
            .sorted { ($0.pixels, $0.size ?? 0) > ($1.pixels, $1.size ?? 0) }
        let others = copies.filter { !isSameLength($0.runTimeTicks, main.runTimeTicks) }

        let named = sameLength.enumerated().map { index, copy in
            (copy, name(at: index, of: sameLength.count))
        } + others.map { ($0, $0.name ?? "Another Version") }
        return named.map { copy, name in
            let size = copy.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            return Choice(id: copy.id, title: [name, size].compactMap { $0 }.joined(separator: " · "))
        }
    }

    private static func name(at index: Int, of count: Int) -> String {
        if count == 1 { return "Standard" }
        if index == 0 { return "Best Picture" }
        return index == count - 1 ? "Smaller" : "Good Picture"
    }
}

/// Remembers which copy someone picked for a title, wherever they start it from next time.
public final class VideoCopyStore: @unchecked Sendable {
    private struct Entry: Codable {
        let titleID: String
        let userID: String
        let copyID: String
    }

    private static let limit = 200
    private let defaults: UserDefaults
    private let key = "easyfin.videoCopies"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func copyID(for titleID: String, userID: String) -> String? {
        entries.last { $0.titleID == titleID && $0.userID == userID }?.copyID
    }

    /// - Parameter copyID: The copy to play, or `nil` to choose automatically again.
    public func choose(_ copyID: String?, for titleID: String, userID: String) {
        var entries = entries.filter { $0.titleID != titleID || $0.userID != userID }
        if let copyID {
            entries.append(Entry(titleID: titleID, userID: userID, copyID: copyID))
        }
        let kept = Array(entries.suffix(Self.limit))
        guard let data = Diagnostics.attempt("Saving a version", in: .storage, {
            try JSONEncoder().encode(kept)
        }) else { return }
        defaults.set(data, forKey: key)
    }

    private var entries: [Entry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return Diagnostics.attempt("Reading versions", in: .storage) {
            try JSONDecoder().decode([Entry].self, from: data)
        } ?? []
    }
}

extension PlaybackInfoResponse {
    /// The copy to play: the one someone picked, or the best picture that doesn't make the server convert the video.
    /// Versions of another length, such as an extended cut, only play when someone picks them.
    func source(for itemID: String, preferredID: String?) -> MediaSourceInfo? {
        if let preferredID, let picked = mediaSources.first(where: { $0.id == preferredID && $0.isPlayable }) {
            return picked
        }
        let main = mediaSources.first { $0.id == itemID } ?? mediaSources.first
        let copies = mediaSources.filter {
            $0.isPlayable && VideoCopy.isSameLength($0.runTimeTicks, main?.runTimeTicks)
        }
        let ready = copies.filter { !$0.needsVideoConversion }
        // Converting takes less work the smaller the original is.
        guard !ready.isEmpty else { return copies.min { $0.pixels < $1.pixels } ?? mediaSources.first }
        return ready.reduce(ready[0]) { best, copy in copy.isBetter(than: best) ? copy : best }
    }
}

private extension MediaSourceInfo {
    var isPlayable: Bool {
        supportsDirectPlay == true || supportsDirectStream == true || transcodingUrl != nil
    }

    var pixels: Int {
        let picture = mediaStreams?.first { $0.type == "Video" }
        return (picture?.width ?? 0) * (picture?.height ?? 0)
    }

    func isBetter(than other: MediaSourceInfo) -> Bool {
        if pixels != other.pixels { return pixels > other.pixels }
        return supportsDirectPlay == true && other.supportsDirectPlay != true
    }
}

extension MediaSourceInfo {
    /// Whether the server must make a new picture, which is slow, instead of only repackaging the file.
    var needsVideoConversion: Bool {
        if supportsDirectPlay == true || supportsDirectStream == true { return false }
        guard let transcodingUrl, let query = URLComponents(string: transcodingUrl)?.queryItems,
              let reasons = query.first(where: { $0.name.lowercased() == "transcodereasons" })?.value else { return true }
        var repackaging: Set = ["ContainerNotSupported", "AudioCodecNotSupported", "AudioChannelsNotSupported",
                                "AudioProfileNotSupported", "AudioSampleRateNotSupported", "AudioBitDepthNotSupported",
                                "AudioBitrateNotSupported", "AudioIsExternal", "SecondaryAudioNotSupported",
                                "StreamCountExceedsLimit", "DirectPlayError", "VideoCodecTagNotSupported"]
        // Subtitles go along beside the picture, unless the server has to draw them on it.
        if query.first(where: { $0.name.lowercased() == "subtitlemethod" })?.value != "Encode" {
            repackaging.insert("SubtitleCodecNotSupported")
        }
        return !reasons.split(separator: ",").allSatisfy { repackaging.contains(String($0)) }
    }
}
