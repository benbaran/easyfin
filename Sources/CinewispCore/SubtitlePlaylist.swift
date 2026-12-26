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

    /// - Parameter url: Where the playlist came from. Its relative addresses are completed with it.
    public static func corrected(_ playlist: String, from url: URL) -> String {
        playlist
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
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
