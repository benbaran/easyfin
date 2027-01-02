import Foundation

/// One of the files of a movie or an episode that the library keeps in several, such as a film on two discs.
public struct VideoPart: Codable, Equatable, Hashable, Sendable {
    /// The first file has the identifier of the whole title.
    public let titleID: String
    public let number: Int
    public let count: Int
    /// What the title is called without the number.
    public let titleName: String
    /// The length of the first file.
    let firstTicks: Int64

    /// A little before the end, so another app goes on with the next file soon.
    static let endMargin = 5 * Int64(Ticks.perSecond)

    public var isLast: Bool { number == count }
}

extension JellyfinItem {
    /// Whether the library keeps this title in several files. What it says about its length and place is only true for the first.
    public var isSplit: Bool { part == nil && (partCount ?? 1) > 1 }

    /// The title that this belongs to, or is.
    public var titleID: String { part?.titleID ?? id }

    /// How much of the title was watched, between 0 and 1.
    public var watchedFraction: Double {
        let fraction = min(max((userData?.playedPercentage ?? 0) / 100, 0), 1)
        return isSplit ? fraction / Double(partCount ?? 1) : fraction
    }

    /// Every file as a video of its own, with this title's name and pictures.
    func split(before others: [JellyfinItem]) -> [JellyfinItem] {
        guard !others.isEmpty else { return [self] }
        return ([self] + others).enumerated().map { index, file in
            copy(
                id: file.id,
                name: "\(name) · Part \(index + 1)",
                runTimeTicks: file.runTimeTicks,
                part: VideoPart(
                    titleID: id, number: index + 1, count: others.count + 1, titleName: name, firstTicks: runTimeTicks ?? 0
                ),
                userData: file.userData ?? UserData(playbackPositionTicks: 0, played: false)
            )
        }
    }

    /// Whether only the last seconds are left, which is how the app remembers that the next part comes.
    private var isNearlyOver: Bool {
        guard let position = userData?.playbackPositionTicks, position > 0, let runTimeTicks else { return false }
        return position >= runTimeTicks - VideoPart.endMargin - Int64(Ticks.perSecond)
    }

    /// Where to go on in a title, as a position in its list of parts.
    public static func partToPlay(in parts: [JellyfinItem]) -> Int {
        guard parts.count > 1, let first = parts.first else { return 0 }
        // The server writes every date in the same way, so they sort as text.
        func latest(_ choices: [Int]) -> Int? {
            choices.max { (parts[$0].userData?.lastPlayed ?? "", $0) < (parts[$1].userData?.lastPlayed ?? "", $1) }
        }
        guard first.isNearlyOver else {
            // Nobody is between two parts, so it's wherever someone stopped, or a fresh start.
            return latest(parts.indices.filter { parts[$0].hasProgress }) ?? 0
        }
        // Anything older is from the last time someone watched all of it.
        let since = parts.indices.dropFirst().filter {
            (parts[$0].hasProgress || parts[$0].userData?.played == true)
                && (parts[$0].userData?.lastPlayed ?? "") > (first.userData?.lastPlayed ?? "")
        }
        guard let last = latest(since) else { return 1 }
        return parts[last].hasProgress ? last : min(last + 1, parts.count - 1)
    }
}
