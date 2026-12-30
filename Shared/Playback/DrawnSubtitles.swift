import AVFoundation
import CinewispCore
import Observation

/// What people say in a downloaded video. Apple's player can't add a subtitle file to a video on this device, so the
/// app draws the words itself. The system shows the subtitles of all others.
@MainActor
@Observable
final class DrawnSubtitles {
    private(set) var text: String?
    private var cues: SubtitleCues?
    @ObservationIgnored private var observer: (player: AVPlayer, token: Any)?

    /// Whether there are any words to draw.
    var isAvailable: Bool { cues != nil }
    var isRunning: Bool { observer != nil }

    /// - Parameter delay: How many seconds later to show them, which can change at any time.
    func start(_ cues: SubtitleCues?, on player: AVPlayer, delay: @escaping @MainActor () -> Double) {
        self.cues = cues
        let token = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let text = self.cues?.text(at: time.seconds - delay())
                if text != self.text {
                    self.text = text
                }
            }
        }
        observer = (player, token)
    }

    func stop() {
        if let observer {
            observer.player.removeTimeObserver(observer.token)
        }
        observer = nil
        text = nil
        cues = nil
    }
}
