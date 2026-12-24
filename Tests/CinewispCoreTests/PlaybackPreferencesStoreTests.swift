@testable import CinewispCore
import Foundation
import Testing

@Suite
struct PlaybackPreferencesStoreTests {
    @Test
    func persistsPlaybackSpeedAndSubtitleAppearance() throws {
        let suiteName = "CinewispPlaybackTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let store = PlaybackPreferencesStore(defaults: defaults)

        #expect(store.load() == .defaults)
        store.save(speed: 1.5)
        store.save(appearance: .highContrast)

        #expect(store.load() == PlaybackPreferences(
            playbackSpeed: 1.5,
            subtitleAppearance: .highContrast
        ))
    }

    @Test
    func loadsExistingPlaybackPreferences() throws {
        let suiteName = "CinewispPlaybackTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let preferences = PlaybackPreferences(playbackSpeed: 1.5, subtitleAppearance: .highContrast)
        defaults.set(try JSONEncoder().encode(preferences), forKey: "easyfin.playbackPreferences")

        #expect(PlaybackPreferencesStore(defaults: defaults).load() == preferences)
    }

    @Test
    func recoversFromMalformedPreferences() throws {
        let suiteName = "CinewispPlaybackTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("invalid".utf8), forKey: "easyfin.playbackPreferences")

        #expect(PlaybackPreferencesStore(defaults: defaults).load() == .defaults)
    }
}
