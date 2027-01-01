import Foundation

/// How much of a video in pieces is here. Saved after every piece, so nothing is lost when the app ends.
struct PiecesProgress: Codable {
    let recipe: String
    let seconds: [Double]
    /// Changes each time the download goes on, so a late piece from before can't mix with the new ones.
    var attempt: String
    /// How many are in the file already, and what was written for them. Anything after that isn't complete.
    var joined = 0
    var bytes: UInt64 = 0
    var parts: UInt32 = 0
}

/// Joins the pieces of a converted video as they arrive, so it never takes up twice its room.
extension DownloadStore {
    public struct PiecesReceived: Equatable, Sendable {
        public let bytes: Int64
        /// Between 0 and 1.
        public let share: Double
        /// The video is ready to keep, in the same place as any other.
        public let isComplete: Bool
    }

    /// - Returns: The pieces that aren't here yet. Earlier ones stay if they fit.
    public func begin(_ pieces: DownloadPieces, attempt: String, for id: String) throws -> [Int] {
        try piecesLock.withLock {
            if var progress = progress(for: id), progress.recipe == pieces.recipe, progress.seconds == pieces.seconds {
                progress.attempt = attempt
                try save(progress, for: id)
                _ = try join(&progress, for: id)
            } else {
                removePieces(for: id)
                try FileManager.default.createDirectory(at: piecesFolder(for: id), withIntermediateDirectories: true)
                try save(PiecesProgress(recipe: pieces.recipe, seconds: pieces.seconds, attempt: attempt), for: id)
            }
            return missingPieces(for: id)
        }
    }

    /// - Returns: `nil` if nobody waits for this piece anymore.
    public func keepPiece(_ file: URL, index: Int, attempt: String, for id: String) throws -> PiecesReceived? {
        try piecesLock.withLock {
            guard var progress = progress(for: id), progress.attempt == attempt,
                  progress.seconds.indices.contains(index), index >= progress.joined else { return nil }
            // Something that isn't a piece must not take its place.
            _ = try VideoPiece.numbered(Data(contentsOf: file), after: 0)
            let destination = pieceURL(index, for: id)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: file, to: destination)
            return try join(&progress, for: id)
        }
    }

    /// Whether the pieces that are still on their way complete the video.
    public func lacksOnly(_ coming: Set<Int>, attempt: String, for id: String) -> Bool {
        piecesLock.withLock {
            guard let progress = progress(for: id), progress.attempt == attempt else { return false }
            return Set(missingPieces(for: id)).isSubset(of: coming)
        }
    }

    public func receivedPieces(for id: String) -> Int {
        piecesLock.withLock {
            progress(for: id).map { $0.seconds.count - missingPieces(for: id).count } ?? 0
        }
    }

    /// Adds whatever comes next to the file. The piece is only deleted once the file is known to have it.
    private func join(_ progress: inout PiecesProgress, for id: String) throws -> PiecesReceived {
        let file = partialURL(for: id)
        if !FileManager.default.fileExists(atPath: file.path) {
            try Data().write(to: file)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        while progress.joined < progress.seconds.count,
              let piece = try? Data(contentsOf: pieceURL(progress.joined, for: id)) {
            let numbered = try VideoPiece.numbered(piece, after: progress.parts)
            try handle.truncate(atOffset: progress.bytes)
            try handle.seek(toOffset: progress.bytes)
            try handle.write(contentsOf: numbered.data)
            try handle.synchronize()
            progress.joined += 1
            progress.bytes += UInt64(numbered.data.count)
            progress.parts = numbered.count
            try save(progress, for: id)
            try? FileManager.default.removeItem(at: pieceURL(progress.joined - 1, for: id))
        }
        let received = received(progress, for: id)
        if received.isComplete {
            try keep(file, for: id)
            removePieces(for: id)
        }
        return received
    }

    private func received(_ progress: PiecesProgress, for id: String) -> PiecesReceived {
        let waiting = waitingPieces(for: id).filter { $0 >= progress.joined }
        let sizes = waiting.compactMap { try? pieceURL($0, for: id).resourceValues(forKeys: [.fileSizeKey]).fileSize }
        let total = progress.seconds.reduce(0, +)
        let seconds = progress.seconds.prefix(progress.joined).reduce(0, +) + waiting.map { progress.seconds[$0] }.reduce(0, +)
        return PiecesReceived(
            bytes: Int64(progress.bytes) + Int64(sizes.reduce(0, +)),
            share: total > 0 ? seconds / total : 0,
            isComplete: progress.joined == progress.seconds.count
        )
    }

    private func missingPieces(for id: String) -> [Int] {
        guard let progress = progress(for: id) else { return [] }
        let waiting = Set(waitingPieces(for: id))
        return (progress.joined..<progress.seconds.count).filter { !waiting.contains($0) }
    }

    private func waitingPieces(for id: String) -> [Int] {
        ((try? FileManager.default.contentsOfDirectory(atPath: piecesFolder(for: id).path)) ?? []).compactMap { Int($0) }
    }

    private func progress(for id: String) -> PiecesProgress? {
        (try? Data(contentsOf: progressURL(for: id))).flatMap { try? JSONDecoder().decode(PiecesProgress.self, from: $0) }
    }

    private func save(_ progress: PiecesProgress, for id: String) throws {
        try JSONEncoder().encode(progress).write(to: progressURL(for: id), options: .atomic)
    }

    private func removePieces(for id: String) {
        for url in [progressURL(for: id), partialURL(for: id), piecesFolder(for: id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func pieceURL(_ index: Int, for id: String) -> URL { piecesFolder(for: id).appending(path: String(index)) }
    private func piecesFolder(for id: String) -> URL { folder(for: id).appending(path: "pieces", directoryHint: .isDirectory) }
    private func partialURL(for id: String) -> URL { folder(for: id).appending(path: "partial.mp4") }
    private func progressURL(for id: String) -> URL { folder(for: id).appending(path: "pieces.json") }
}
