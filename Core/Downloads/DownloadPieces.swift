import Foundation
import os

/// A converted video as the library sends it: a beginning, and then many pieces of a few seconds. A pause only costs the
/// piece that's on its way, while a converted file would have to start over.
public struct DownloadPieces: Equatable, Sendable {
    /// The beginning comes first.
    public let addresses: [URL]
    /// How long each piece plays. The beginning only describes the video.
    public let seconds: [Double]
    /// What the library was asked for. Only pieces of the same recipe fit together, even if they come from another day.
    public let recipe: String

    /// - Returns: `nil` if the list isn't complete, or its pieces can't simply be joined.
    init?(list: String, at address: URL, recipe: String) {
        let lines = list.split(whereSeparator: \.isNewline)
        guard lines.contains("#EXT-X-ENDLIST"), !lines.contains(where: { $0.hasPrefix("#EXT-X-BYTERANGE") }) else { return nil }
        let beginnings = lines.filter { $0.hasPrefix("#EXT-X-MAP:") }
        guard beginnings.count == 1, let beginning = beginnings[0].firstMatch(of: /URI="([^"]+)"/)?.1,
              !beginnings[0].contains("BYTERANGE") else { return nil }
        let pieces = lines.filter { !$0.hasPrefix("#") }
        let lengths = lines.compactMap { $0.firstMatch(of: /^#EXTINF:([0-9.]+)/).flatMap { Double($0.1) } }
        let addresses = ([beginning] + pieces).compactMap { URL(string: String($0), relativeTo: address)?.absoluteURL }
        guard !pieces.isEmpty, lengths.count == pieces.count, addresses.count == pieces.count + 1 else { return nil }
        self.addresses = addresses
        seconds = [0] + lengths
        self.recipe = recipe
    }

    /// Newer kinds of connections carry a hundred requests at once, whatever the limit is. The library would jump around in
    /// the film and start converting again each time, so there a single file is better.
    static func arriveInOrder(over connection: String?) -> Bool {
        connection.map { $0.lowercased().hasPrefix("http/1") } ?? true
    }

    /// The list of pieces that a list of streams leads to.
    static func streamAddress(in list: String, at address: URL) -> URL? {
        list.split(whereSeparator: \.isNewline).first { !$0.hasPrefix("#") }
            .flatMap { URL(string: String($0), relativeTo: address)?.absoluteURL }
    }

    /// Everything that the library was asked for, without what's different each time.
    static func recipe(of address: URL) -> String {
        let components = URLComponents(url: address, resolvingAgainstBaseURL: false)
        let wishes = (components?.queryItems ?? [])
            .filter { !["playsessionid", "apikey", "api_key", "deviceid"].contains($0.name.lowercased()) }
            .map { "\($0.name)=\($0.value ?? "")" }
            .sorted()
        return ([components?.path ?? ""] + wishes).joined(separator: "&")
    }
}

/// Notices over what kind of connection an answer came, such as "http/1.1" or "h2".
final class ConnectionObserver: NSObject, URLSessionTaskDelegate, Sendable {
    private let observed = OSAllocatedUnfairLock<String?>(initialState: nil)

    var kind: String? { observed.withLock { $0 } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let kind = metrics.transactionMetrics.last?.networkProtocolName else { return }
        observed.withLock { $0 = kind }
    }
}

/// Lets pieces that the library made at different times follow each other in one file.
enum VideoPiece {
    struct Damaged: Error {}

    /// The library counts the parts of a video again after each pause, but Apple's player stops where the count does.
    /// - Returns: The same piece with its parts numbered on from `count`, and the new count.
    static func numbered(_ piece: Data, after count: UInt32) throws -> (data: Data, count: UInt32) {
        var data = Data(piece)
        var count = count
        for part in try boxes(in: data, 0..<data.count) where part.type == "moof" {
            for box in try boxes(in: data, part.content) where box.type == "mfhd" {
                guard box.content.count >= 8 else { throw Damaged() }
                count += 1
                let start = box.content.lowerBound + 4
                data.replaceSubrange(start..<start + 4, with: withUnsafeBytes(of: count.bigEndian) { Data($0) })
            }
        }
        return (data, count)
    }

    /// - Throws: `Damaged` when the boxes don't fill the piece exactly, such as when it ends early or isn't a video.
    private static func boxes(in data: Data, _ range: Range<Int>) throws -> [(type: String, content: Range<Int>)] {
        func number(at position: Int, bytes: Int) -> UInt64 {
            data[position..<position + bytes].reduce(0) { $0 << 8 | UInt64($1) }
        }
        var found: [(type: String, content: Range<Int>)] = []
        var position = range.lowerBound
        while position < range.upperBound {
            guard position + 8 <= range.upperBound else { throw Damaged() }
            var size = number(at: position, bytes: 4)
            var header = 8
            if size == 1, position + 16 <= range.upperBound {
                size = number(at: position + 8, bytes: 8)
                header = 16
            }
            guard size >= header, size <= UInt64(range.upperBound - position) else { throw Damaged() }
            let type = String(bytes: data[position + 4..<position + 8], encoding: .ascii) ?? ""
            found.append((type, position + header..<position + Int(size)))
            position += Int(size)
        }
        guard !found.isEmpty else { throw Damaged() }
        return found
    }
}
