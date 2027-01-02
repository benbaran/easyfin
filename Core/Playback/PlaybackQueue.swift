import Foundation

public enum RepeatMode: String, CaseIterable, Identifiable, Sendable {
    case off
    case all
    case one

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off:
            return "Off"
        case .all:
            return "All Songs"
        case .one:
            return "This Song"
        }
    }
}

/// What plays, in order, and where playback is. Shuffling keeps the current item and can be undone.
public struct PlaybackQueue: Equatable, Sendable {
    public private(set) var items: [JellyfinItem]
    public private(set) var index: Int
    public var repeatMode = RepeatMode.off
    /// Where each item belongs in the original order, while shuffled.
    private var originalPositions: [Int]?

    /// - Parameter items: Must contain at least one item.
    public init(items: [JellyfinItem], startingAt item: JellyfinItem) {
        precondition(!items.isEmpty, "A queue needs something to play.")
        self.items = items
        index = items.firstIndex(of: item) ?? 0
    }

    public var current: JellyfinItem { items[index] }
    public var isShuffled: Bool { originalPositions != nil }
    public var isAtEnd: Bool { index == items.count - 1 }

    /// The item that Next leads to, or `nil` at the end. Repeating everything continues with the first item.
    public var nextIndex: Int? {
        if !isAtEnd { return index + 1 }
        return repeatMode == .all && items.count > 1 ? 0 : nil
    }

    public var previousIndex: Int? {
        index > 0 ? index - 1 : nil
    }

    public mutating func move(to index: Int) {
        guard items.indices.contains(index) else { return }
        self.index = index
    }

    /// Adds an item at the end and moves to it.
    public mutating func continueWith(_ item: JellyfinItem) {
        originalPositions?.append(items.count)
        items.append(item)
        index = items.count - 1
    }

    /// Adds what's still arriving from a long list. While shuffled, each one lands somewhere after the current item.
    public mutating func append(_ more: [JellyfinItem]) {
        // The files of one title stay together.
        let start = (currentParts.last ?? index) + 1
        for item in more {
            originalPositions?.append(items.count)
            items.append(item)
            if originalPositions != nil {
                let place = Int.random(in: start...(items.count - 1))
                items.swapAt(place, items.count - 1)
                originalPositions?.swapAt(place, items.count - 1)
            }
        }
    }

    /// Puts the files of the current item in its place, and moves to one of them.
    public mutating func split(into parts: [JellyfinItem], startingAt part: Int) {
        guard parts.indices.contains(part) else { return }
        items.replaceSubrange(index...index, with: parts)
        if let positions = originalPositions {
            let position = positions[index]
            var shifted = positions.map { $0 > position ? $0 + parts.count - 1 : $0 }
            shifted.replaceSubrange(index...index, with: parts.indices.map { position + $0 })
            originalPositions = shifted
        }
        index += part
    }

    /// Where the files of the current title are, or nothing if it's in one piece.
    public var currentParts: [Int] {
        guard let part = current.part else { return [] }
        return items.indices.filter { items[$0].part?.titleID == part.titleID }
    }

    /// The next file of the current title, if it has one.
    public var nextPart: JellyfinItem? {
        currentParts.first { $0 > index }.map { items[$0] }
    }

    public mutating func shuffle() {
        var generator = SystemRandomNumberGenerator()
        shuffle(using: &generator)
    }

    /// Everything else plays after the current item, so nothing is skipped.
    public mutating func shuffle<Generator: RandomNumberGenerator>(using generator: inout Generator) {
        let positions = originalPositions ?? Array(items.indices)
        let others = items.indices.filter { $0 != index }.shuffled(using: &generator)
        let order = [index] + others
        items = order.map { items[$0] }
        originalPositions = order.map { positions[$0] }
        index = 0
    }

    public mutating func restoreOrder() {
        guard let originalPositions else { return }
        let order = originalPositions.indices.sorted { originalPositions[$0] < originalPositions[$1] }
        let position = originalPositions[index]
        items = order.map { items[$0] }
        index = position
        self.originalPositions = nil
    }
}
