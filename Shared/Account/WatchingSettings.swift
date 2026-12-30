import CinewispCore
import Observation

/// The choices about watching that every device's settings offer. Each change is saved right away.
@MainActor
@Observable
final class WatchingSettings {
    var autoplaysNextEpisode: Bool {
        didSet { store.update { $0.autoplaysNextEpisode = autoplaysNextEpisode } }
    }
    var videoQuality: VideoQuality {
        didSet { store.update { $0.videoQuality = videoQuality } }
    }
    private let store: PlaybackPreferencesStore

    init(store: PlaybackPreferencesStore = PlaybackPreferencesStore()) {
        self.store = store
        let saved = store.load()
        autoplaysNextEpisode = saved.autoplaysNextEpisode
        videoQuality = saved.videoQuality
    }

    /// The player has the same choices, so they may have changed since.
    func reload() {
        let saved = store.load()
        if saved.autoplaysNextEpisode != autoplaysNextEpisode {
            autoplaysNextEpisode = saved.autoplaysNextEpisode
        }
        if saved.videoQuality != videoQuality {
            videoQuality = saved.videoQuality
        }
    }
}
