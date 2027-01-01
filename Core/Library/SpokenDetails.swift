import Foundation

/// A title's details in whole words, for people who hear them. "S2 E4" and "18m" are hard to follow aloud.
extension JellyfinItem {
    public var spokenDuration: String? {
        minutes.map { SpokenTime.text(minutes: $0) }
    }

    public var spokenRemainingDuration: String? {
        remainingMinutes.map { "\(SpokenTime.text(minutes: $0)) left" }
    }

    public var spokenEpisodeNumber: String? {
        guard let parentIndexNumber, let indexNumber else { return nil }
        return "Season \(parentIndexNumber), Episode \(indexNumber)"
    }

    public var spokenNumberedName: String {
        [spokenEpisodeNumber, name].compactMap { $0 }.joined(separator: ", ")
    }

    public var spokenEpisodeLabel: String? {
        guard let seriesName else { return nil }
        return [seriesName, spokenEpisodeNumber].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Lengths of time in whole words, in English like the rest of the app.
public enum SpokenTime {
    public static func text(minutes: Int) -> String {
        text(seconds: Double(minutes) * 60, units: [.hours, .minutes])
    }

    public static func text(seconds: Double) -> String {
        text(seconds: seconds, units: [.hours, .minutes, .seconds])
    }

    private static func text(seconds: Double, units: Set<Duration.UnitsFormatStyle.Unit>) -> String {
        Duration.seconds(seconds.isFinite ? Int(max(seconds, 0)) : 0)
            .formatted(.units(allowed: units, width: .wide).locale(Locale(identifier: "en_US")))
    }
}
