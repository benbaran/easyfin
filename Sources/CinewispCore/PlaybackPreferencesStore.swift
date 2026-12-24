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
    public let playbackSpeed: Float
    public let subtitleAppearance: SubtitleAppearance

    public init(playbackSpeed: Float, subtitleAppearance: SubtitleAppearance) {
        self.playbackSpeed = playbackSpeed
        self.subtitleAppearance = subtitleAppearance
    }

    public static let defaults = PlaybackPreferences(
        playbackSpeed: 1,
        subtitleAppearance: .standard
    )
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

    public func save(speed: Float) {
        save(PlaybackPreferences(
            playbackSpeed: speed,
            subtitleAppearance: load().subtitleAppearance
        ))
    }

    public func save(appearance: SubtitleAppearance) {
        save(PlaybackPreferences(
            playbackSpeed: load().playbackSpeed,
            subtitleAppearance: appearance
        ))
    }

    private func save(_ preferences: PlaybackPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: key)
    }
}
