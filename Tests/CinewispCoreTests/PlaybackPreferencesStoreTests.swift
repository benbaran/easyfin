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
        store.update { $0.playbackSpeed = 1.5 }
        store.update { $0.subtitleAppearance = .highContrast }
        store.update { $0.autoplaysNextEpisode = false }
        store.update { $0.languages.audio = "jpn" }
        store.update { $0.languages.subtitles = .language("eng") }
        store.update { $0.videoQuality = .best }

        #expect(store.load() == PlaybackPreferences(
            playbackSpeed: 1.5,
            subtitleAppearance: .highContrast,
            autoplaysNextEpisode: false,
            languages: PlaybackLanguages(audio: "jpn", subtitles: .language("eng")),
            videoQuality: .best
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
    func keepsChoicesSavedBeforeNewerSettingsExisted() throws {
        let suiteName = "CinewispPlaybackTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let saved = #"{"playbackSpeed":1.25,"subtitleAppearance":"large"}"#
        defaults.set(Data(saved.utf8), forKey: "easyfin.playbackPreferences")

        #expect(PlaybackPreferencesStore(defaults: defaults).load() == PlaybackPreferences(
            playbackSpeed: 1.25,
            subtitleAppearance: .large
        ))
    }

    @Test
    func limitsVideoOnlyWhenDataShouldBeSaved() {
        #expect(VideoQuality.automatic.maxBitrate(isDataLimited: false) == VideoQuality.unlimitedBitrate)
        #expect(VideoQuality.automatic.maxBitrate(isDataLimited: true) == VideoQuality.dataSavingBitrate)
        #expect(VideoQuality.saveData.maxBitrate(isDataLimited: false) == VideoQuality.dataSavingBitrate)
        #expect(VideoQuality.best.maxBitrate(isDataLimited: true) == VideoQuality.unlimitedBitrate)
        #expect(Set(VideoQuality.allCases.map(\.title)).count == VideoQuality.allCases.count)
        #expect(Set(VideoQuality.allCases.map(\.explanation)).count == VideoQuality.allCases.count)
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
