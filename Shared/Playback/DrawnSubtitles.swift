import AVFoundation
import CinewispCore
import Observation

/// What people say, for videos whose player doesn't have the words: Apple's player can't add a subtitle file to a video
/// that's on this device or sent as it is, nor show the subtitles of a stream earlier or later. The app draws them then,
/// and the video goes on. The system shows all others.
@MainActor
@Observable
final class DrawnSubtitles {
    private(set) var text: String?
    private(set) var cues: SubtitleCues?
    @ObservationIgnored private var observer: (player: AVPlayer, token: Any)?

    /// Whether there are any words to draw.
    var isAvailable: Bool { cues != nil }
    var isRunning: Bool { observer != nil }

    /// - Parameter delay: How many seconds later to show them, which can change at any time.
    func start(_ cues: SubtitleCues?, on player: AVPlayer, delay: @escaping @MainActor () -> Double) {
        stop()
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
