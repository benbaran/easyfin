import Foundation

public enum SubtitleAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case large
    /// Named after what it first promised. The system decides how dark the box behind the words is.
    case largest = "highContrast"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard:
            return "Standard"
        case .large:
            return "Larger"
        case .largest:
            return "Largest"
        }
    }

    /// How tall the letters are, compared with the picture. `nil` follows the choice in the device's own settings.
    public var percentOfPicture: Double? {
        switch self {
        case .standard: nil
        case .large: 6
        case .largest: 8
        }
    }
}

/// The last languages someone picked while watching. `nil` leaves the choice to the server.
public struct PlaybackLanguages: Codable, Equatable, Sendable {
    public enum Subtitles: Codable, Equatable, Sendable {
        case off
        case language(String)
    }

    public var audio: String?
    public var subtitles: Subtitles?

    public init(audio: String? = nil, subtitles: Subtitles? = nil) {
        self.audio = audio
        self.subtitles = subtitles
    }

    /// The subtitles to show for a downloaded video, or -1 for none.
    public func subtitleIndex(in tracks: [PlaybackTrack]) -> Int {
        guard case .language(let language) = subtitles else { return -1 }
        return tracks.first { $0.language == language }?.index ?? -1
    }
}

public struct PlaybackPreferences: Codable, Equatable, Sendable {
    public var playbackSpeed: Float
    public var subtitleAppearance: SubtitleAppearance
    public var autoplaysNextEpisode: Bool
    public var languages: PlaybackLanguages
    public var videoQuality: VideoQuality

    public init(
        playbackSpeed: Float = 1,
        subtitleAppearance: SubtitleAppearance = .standard,
        autoplaysNextEpisode: Bool = true,
        languages: PlaybackLanguages = PlaybackLanguages(),
        videoQuality: VideoQuality = .automatic
    ) {
        self.playbackSpeed = playbackSpeed
        self.subtitleAppearance = subtitleAppearance
        self.autoplaysNextEpisode = autoplaysNextEpisode
        self.languages = languages
        self.videoQuality = videoQuality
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
        languages = try container.decodeIfPresent(PlaybackLanguages.self, forKey: .languages)
            ?? defaults.languages
        videoQuality = try container.decodeIfPresent(VideoQuality.self, forKey: .videoQuality)
            ?? defaults.videoQuality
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
              let preferences = Diagnostics.attempt("Reading playback settings", in: .storage, {
                  try JSONDecoder().decode(PlaybackPreferences.self, from: data)
              }) else {
            return .defaults
        }
        return preferences
    }

    /// Changes only the settings that `change` touches and keeps the rest.
    public func update(_ change: (inout PlaybackPreferences) -> Void) {
        var preferences = load()
        change(&preferences)
        guard let data = Diagnostics.attempt("Saving playback settings", in: .storage, {
            try JSONEncoder().encode(preferences)
        }) else { return }
        defaults.set(data, forKey: key)
    }
}
