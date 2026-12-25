import Foundation

public enum SubtitleAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case large
    case highContrast

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard:
            return "Standard"
        case .large:
            return "Larger"
        case .highContrast:
            return "High Contrast"
        }
    }
}

public struct PlaybackPreferences: Codable, Equatable, Sendable {
    public var playbackSpeed: Float
    public var subtitleAppearance: SubtitleAppearance
    public var autoplaysNextEpisode: Bool

    public init(
        playbackSpeed: Float = 1,
        subtitleAppearance: SubtitleAppearance = .standard,
        autoplaysNextEpisode: Bool = true
    ) {
        self.playbackSpeed = playbackSpeed
        self.subtitleAppearance = subtitleAppearance
        self.autoplaysNextEpisode = autoplaysNextEpisode
    }

    /// Choices saved by an earlier version don't include newer settings, which use their defaults.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        playbackSpeed = try container.decodeIfPresent(Float.self, forKey: .playbackSpeed)
            ?? defaults.playbackSpeed
        subtitleAppearance = try container.decodeIfPresent(SubtitleAppearance.self, forKey: .subtitleAppearance)
            ?? defaults.subtitleAppearance
        autoplaysNextEpisode = try container.decodeIfPresent(Bool.self, forKey: .autoplaysNextEpisode)
            ?? defaults.autoplaysNextEpisode
    }

    public static let defaults = PlaybackPreferences()
}

public final class PlaybackPreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "easyfin.playbackPreferences"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> PlaybackPreferences {
        guard let data = defaults.data(forKey: key),
              let preferences = try? JSONDecoder().decode(PlaybackPreferences.self, from: data) else {
            return .defaults
        }
        return preferences
    }

    /// Changes only the settings that `change` touches and keeps the rest.
    public func update(_ change: (inout PlaybackPreferences) -> Void) {
        var preferences = load()
        change(&preferences)
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: key)
    }
}
