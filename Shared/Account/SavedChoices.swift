import CinewispCore
import Foundation

/// What someone chose about watching and browsing, in the storage that this app was given.
/// Demo Mode and tests have storage of their own, so they never change the choices in someone's real app.
struct SavedChoices {
    let defaults: UserDefaults
    let playback: PlaybackPreferencesStore
    let copies: VideoCopyStore
    let filters: LibraryFilterStore

    init(defaults: UserDefaults) {
        self.defaults = defaults
        playback = PlaybackPreferencesStore(defaults: defaults)
        copies = VideoCopyStore(defaults: defaults)
        filters = LibraryFilterStore(defaults: defaults)
    }
}
