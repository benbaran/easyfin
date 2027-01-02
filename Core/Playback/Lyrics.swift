import Foundation

/// The words of a song. Some libraries also know when each line is sung.
public struct Lyrics: Equatable, Sendable {
    public struct Line: Equatable, Identifiable, Sendable {
        public let id: Int
        public let text: String
        /// When the line begins, in seconds.
        public let start: Double?
    }

    public let lines: [Line]

    /// - Parameter lines: What the server sent. Empty lines stay, because they separate verses.
    init?(_ lines: [(text: String, startTicks: Int64?)]) {
        let texts = lines.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let first = texts.firstIndex(where: { !$0.isEmpty }), let last = texts.lastIndex(where: { !$0.isEmpty }) else { return nil }
        // Times only help if every line has one.
        let isTimed = lines.allSatisfy { $0.startTicks != nil }
        self.lines = (first...last).map {
            Line(id: $0, text: texts[$0], start: isTimed ? lines[$0].startTicks.map(Ticks.seconds) : nil)
        }
    }

    public var isTimed: Bool { lines.first?.start != nil }

    /// The line that's sung at a moment, or `nil` before the first one.
    public func line(at seconds: Double) -> Line? {
        lines.last { line in line.start.map { $0 <= seconds } ?? false }
    }
}
