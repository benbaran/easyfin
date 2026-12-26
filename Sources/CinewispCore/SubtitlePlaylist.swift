import Foundation

/// Corrects the timing of a server's text subtitles in MP4 streams.
///
/// The server times its subtitles for TS streams, which start 10 seconds into their own clock. MP4 streams start at
/// zero, so the same subtitles would appear at the wrong moment. The server can leave that offset out, but it never
/// offers to in its playlists, so the app reads the playlists itself and asks for it. Video still comes straight from
/// the server.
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
    public static func corrected(_ playlist: String, from url: URL, delay: Double = 0) -> String {
        let lines = playlist.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        if delay != 0, let moved = moved(lines, from: url, by: delay) {
            return moved
        }
        return lines
            .map { line in
                if line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=SUBTITLES") {
                    return routedThroughApp(String(line), from: url)
                }
                guard !line.hasPrefix("#"), !line.allSatisfy(\.isWhitespace) else { return String(line) }
                let address = line.trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "AddVttTimeMap=true", with: "AddVttTimeMap=false", options: .caseInsensitive)
                return URL(string: address, relativeTo: url)?.absoluteString ?? address
            }
            .joined(separator: "\n")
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
        guard let start = line.range(of: "URI=\""),
              let end = line.range(of: "\"", range: start.upperBound..<line.endIndex),
              let list = URL(string: String(line[start.upperBound..<end.lowerBound]), relativeTo: url),
              let address = appURL(for: list.absoluteURL) else {
            return line
        }
        return line.replacingCharacters(in: start.upperBound..<end.lowerBound, with: address.absoluteString)
    }
}
