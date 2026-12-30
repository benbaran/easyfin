import AVFoundation
import Observation
import SwiftUI

/// What the player window and the Playback menu share.
@MainActor
@Observable
final class MacPlayerModel {
    private static let volumeKey = "easyfin.macVolume"
    static let skipSeconds = 10.0

    let picture = VideoPicture()
    private(set) var volume: Float
    private(set) var isMuted = false
    private weak var player: AVPlayer?
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        volume = defaults.object(forKey: Self.volumeKey) as? Float ?? 1
    }

    func use(_ player: AVPlayer?) {
        self.player = player
        if let player {
            picture.show(player)
        }
        applyVolume()
    }

    func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        isMuted = false
        defaults.set(volume, forKey: Self.volumeKey)
        applyVolume()
    }

    func changeVolume(by amount: Float) {
        setVolume(volume + amount)
    }

    func toggleMuted() {
        isMuted.toggle()
        applyVolume()
    }

    private func applyVolume() {
        player?.volume = volume
        player?.isMuted = isMuted
    }
}

extension FocusedValues {
    /// Whether the player's window is the one in use.
    @Entry var isPlayerWindow: Bool?
}
