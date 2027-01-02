import Foundation

/// Which piece of a converted video to ask for next, and when, over a connection that carries a hundred requests at once.
/// Asked for everything, the library may jump around in the film, and the last pieces wait a minute or longer for an answer.
///
/// While the app is open, a few pieces are on their way, and each one that arrives makes room for another. A closed app
/// can't do that, so the system gets all the others beforehand, each with a time that follows how quickly they arrived.
public struct PiecePacer: Sendable {
    public struct Piece: Hashable, Sendable {
        public let id: String
        public let index: Int

        public init(id: String, index: Int) {
            self.id = id
            self.index = index
        }
    }

    /// The library converts on for requests that are less than 24 seconds ahead, and starts again for others.
    public static let atOnce = 3
    /// A little slower than the library, which then stays ahead.
    private static let margin = 1.25

    private struct Video {
        let id: String
        /// In the order of the film.
        var waiting: [Int]
        var moving: Set<Int> = []
        var arrivals: [Date] = []
        /// Until the library shows how quick it is: twice as fast as the video plays.
        let expectedPace: Double

        var isDone: Bool { waiting.isEmpty && moving.isEmpty }

        /// How many seconds pass between two pieces.
        var pace: Double {
            guard let first = arrivals.first, let last = arrivals.last, arrivals.count > PiecePacer.atOnce else { return expectedPace }
            return max(0.1, last.timeIntervalSince(first) / Double(arrivals.count - 1) * PiecePacer.margin)
        }
    }

    /// The library converts one after the other.
    private var videos: [Video] = []

    public init() {}

    /// - Parameter missing: The pieces that aren't here yet, in the order of the film.
    public mutating func add(_ id: String, missing: [Int], of pieces: DownloadPieces) {
        remove(id)
        let seconds = pieces.seconds.reduce(0, +) / Double(max(1, pieces.seconds.count - 1))
        videos.append(Video(id: id, waiting: missing, expectedPace: seconds / 2))
    }

    public mutating func remove(_ id: String) {
        videos.removeAll { $0.id == id }
    }

    /// - Returns: The pieces to ask for right away.
    public mutating func next() -> [Piece] {
        guard !videos.isEmpty else { return [] }
        let free = Self.atOnce - videos[0].moving.count
        guard free > 0 else { return [] }
        let indexes = videos[0].waiting.prefix(free)
        videos[0].waiting.removeFirst(indexes.count)
        videos[0].moving.formUnion(indexes)
        return indexes.map { Piece(id: videos[0].id, index: $0) }
    }

    public mutating func arrived(_ piece: Piece, at date: Date) {
        guard let position = videos.firstIndex(where: { $0.id == piece.id }),
              videos[position].moving.remove(piece.index) != nil else { return }
        // A library gets slower when others watch, so only the latest count.
        videos[position].arrivals = videos[position].arrivals.suffix(19) + [date]
        if videos[position].isDone {
            videos.remove(at: position)
        }
    }

    /// The app is about to sleep.
    /// - Returns: Every other piece, with the time to ask for it.
    public mutating func schedule(from now: Date) -> [(piece: Piece, date: Date)] {
        var date = now
        var schedule: [(piece: Piece, date: Date)] = []
        for position in videos.indices {
            for index in videos[position].waiting {
                date += videos[position].pace
                schedule.append((Piece(id: videos[position].id, index: index), date))
            }
            videos[position].moving.formUnion(videos[position].waiting)
            videos[position].waiting = []
        }
        return schedule
    }

    /// The app is open again, and nobody asked for these pieces yet.
    public mutating func takeBack(_ pieces: some Sequence<Piece>) {
        for piece in pieces {
            guard let position = videos.firstIndex(where: { $0.id == piece.id }),
                  videos[position].moving.remove(piece.index) != nil else { continue }
            videos[position].waiting.append(piece.index)
        }
        for position in videos.indices {
            videos[position].waiting.sort()
            // How long the app slept says nothing about the library.
            videos[position].arrivals = []
        }
    }
}
