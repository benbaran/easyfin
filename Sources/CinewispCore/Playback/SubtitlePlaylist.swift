import Foundation

/// Corrects a server's playlists for MP4 streams: when subtitles show, and what's asked first when a video is resumed.
///
/// The server times its subtitles for TS streams, which start 10 seconds into their own clock. MP4 streams start at
/// zero, so the same subtitles would appear at the wrong moment. The server can leave that offset out, but it never
/// offers to in its playlists, so the app reads the playlists itself and asks for it. Video still comes straight from
/// the server.
///
/// MP4 streams also have an opening that every player needs before any part. The server can only make it by converting,
/// and starts at the beginning of the video to do so, even when someone resumes in the middle. Once a part exists, so
/// does the opening. So the app asks for the part where someone resumes, and only then for the opening.
public enum SubtitlePlaylist {
    private static let schemePrefix = "cinewisp-"

    /// The address that makes the player ask the app, not the server, for a playlist.
    public static func appURL(for url: URL) -> URL? {
        URL(string: schemePrefix + url.absoluteString)
    }

    /// The server's address behind one made with `appURL(for:)`.
    public static func serverURL(for url: URL) -> URL? {
        let address = url.absoluteString
        guard address.hasPrefix(schemePrefix) else { return nil }
        return URL(string: String(address.dropFirst(schemePrefix.count)))
    }

    /// - Parameters:
    ///   - url: Where the playlist came from. Its relative addresses are completed with it.
    ///   - delay: How many seconds later to show the subtitles, or earlier if it's negative.
    ///   - holdsOpening: Whether the player asks the app, not the server, for the opening of the video.
    public static func corrected(
        _ playlist: String,
        from url: URL,
        delay: Double = 0,
        holdsOpening: Bool = false
    ) -> String {
        let lines = playlist.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        if delay != 0, let moved = moved(lines, from: url, by: delay) {
            return moved
        }
        return lines.indices
            .map { index in
                let line = lines[index]
                if holdsOpening, line.hasPrefix("#EXT-X-MAP:") {
                    return routedThroughApp(String(line), from: url)
                }
                if line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=SUBTITLES") {
                    return routedThroughApp(String(line), from: url)
                }
                guard !line.hasPrefix("#"), !line.allSatisfy(\.isWhitespace) else { return String(line) }
                let address = line.trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "AddVttTimeMap=true", with: "AddVttTimeMap=false", options: .caseInsensitive)
                guard let complete = URL(string: address, relativeTo: url)?.absoluteURL else { return address }
                let isList = index > 0 && lines[index - 1].hasPrefix("#EXT-X-STREAM-INF:")
                return (holdsOpening && isList ? appURL(for: complete) : nil)?.absoluteString ?? complete.absoluteString
            }
            .joined(separator: "\n")
    }

    /// The opening of a video, and the part that contains a moment.
    /// - Returns: `nil` if this isn't a list of parts with an opening.
    public static func opening(
        of playlist: String,
        from url: URL,
        resumingAt seconds: Double
    ) -> (address: URL, part: URL)? {
        let lines = playlist.split(whereSeparator: \.isNewline)
        guard let map = lines.first(where: { $0.hasPrefix("#EXT-X-MAP:") }),
              let address = Self.address(in: String(map), from: url) else { return nil }
        var end = 0.0
        var part: Substring?
        for line in lines {
            if line.hasPrefix("#EXTINF:") {
                end += Double(line.dropFirst("#EXTINF:".count).prefix { $0 != "," }) ?? 0
            } else if !line.hasPrefix("#") {
                part = line
                if seconds < end { break }
            }
        }
        guard let part, let partAddress = URL(string: String(part), relativeTo: url)?.absoluteURL else { return nil }
        return (address, partAddress)
    }

    /// The server can count time from any moment, so counting from a different one moves every line. That only works for
    /// the whole file at once, not for the usual 30-second pieces.
    /// - Returns: `nil` if this isn't a list of subtitles.
    private static func moved(_ lines: [Substring], from url: URL, by delay: Double) -> String? {
        guard let piece = lines.first(where: { $0.contains(".vtt?") }),
              var components = URLComponents(string: piece.trimmingCharacters(in: .whitespaces)) else { return nil }
        let duration = lines
            .filter { $0.hasPrefix("#EXTINF:") }
            .compactMap { Double($0.dropFirst("#EXTINF:".count).prefix { $0 != "," }) }
            .reduce(0, +)
        let replaced = ["copytimestamps", "addvtttimemap", "startpositionticks", "endpositionticks"]
        components.queryItems = (components.queryItems ?? []).filter { !replaced.contains($0.name.lowercased()) } + [
            URLQueryItem(name: "CopyTimestamps", value: "false"),
            URLQueryItem(name: "AddVttTimeMap", value: "false"),
            URLQueryItem(name: "StartPositionTicks", value: String(Int64(-delay * 10_000_000)))
        ]
        guard let address = components.url(relativeTo: url)?.absoluteString else { return nil }
        return """
        #EXTM3U
        #EXT-X-TARGETDURATION:\(Int(duration.rounded(.up)))
        #EXT-X-VERSION:3
        #EXT-X-MEDIA-SEQUENCE:0
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXTINF:\(duration),
        \(address)
        #EXT-X-ENDLIST

        """
    }

    /// Subtitle lists are playlists too, and hold the addresses that need correcting.
    private static func routedThroughApp(_ line: String, from url: URL) -> String {
        guard let range = addressRange(in: line),
              let address = Self.address(in: line, from: url).flatMap(appURL) else {
            return line
        }
        return line.replacingCharacters(in: range, with: address.absoluteString)
    }

    private static func address(in line: String, from url: URL) -> URL? {
        addressRange(in: line).flatMap { URL(string: String(line[$0]), relativeTo: url)?.absoluteURL }
    }

    private static func addressRange(in line: String) -> Range<String.Index>? {
        guard let start = line.range(of: "URI=\""),
              let end = line.range(of: "\"", range: start.upperBound..<line.endIndex) else { return nil }
        return start.upperBound..<end.lowerBound
    }
}
