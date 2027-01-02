import Foundation

/// Files that the server converts although their end is missing. It lists pieces for the whole stated length, and sends
/// the missing ones without any contents.
public extension JellyfinClient {
    /// Whether nothing follows after about this moment.
    func hasNothing(after seconds: Double, in stream: URL) async -> Bool {
        guard let pieces = await convertedPieces(of: stream) else { return false }
        var end = 0.0
        // The beginning of the file comes first in the list, and isn't a moment of its own.
        guard let current = pieces.seconds.indices.dropFirst().first(where: {
            end += pieces.seconds[$0]
            return end > seconds
        }) else { return false }
        if await isEmpty(pieces.addresses[current]) { return true }
        return current + 1 < pieces.addresses.count ? await isEmpty(pieces.addresses[current + 1]) : false
    }

    /// Whether the end is missing, wherever that begins.
    func isIncomplete(_ stream: URL) async -> Bool {
        guard let last = await convertedPieces(of: stream)?.addresses.last else { return false }
        return await isEmpty(last)
    }

    private func convertedPieces(of stream: URL) async -> DownloadPieces? {
        guard stream.pathExtension.lowercased() == "m3u8" else { return nil }
        return try? await streamPieces(at: stream)
    }

    private func isEmpty(_ piece: URL) async -> Bool {
        guard let data = try? await Self.validatedData(for: mediaRequest(piece), with: urlSession) else { return false }
        return data.count < Self.smallestPiece
    }

    /// In bytes. An empty piece has 24, and even a second of a black and silent picture has more than this.
    private static let smallestPiece = 200
}
