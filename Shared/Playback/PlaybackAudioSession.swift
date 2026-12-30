import AVFoundation

/// Shares the device's sound with other apps, and says when a phone call takes it away. On a Mac, other apps play
/// beside this one, and nobody has to share.
@MainActor
final class PlaybackAudioSession {
    enum Event {
        case interrupted
        case ended(shouldResume: Bool)
        /// The system's media services restarted, which stops every player for good.
        case reset
    }

    /// Where the system announces phone calls and the like.
    private let events: NotificationCenter
    private var observers: [any NSObjectProtocol] = []

    init(events: NotificationCenter) {
        self.events = events
    }

    func activate(forMusic isMusic: Bool) throws {
#if !os(macOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playback,
            mode: isMusic ? .default : .moviePlayback,
            options: []
        )
        try session.setActive(true)
#endif
    }

    func watch(_ onEvent: @escaping @MainActor (Event) -> Void) {
        stopWatching()
#if !os(macOS)
        observers = [
            events.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { notification in
                let type = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionType.init)
                let options = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map(AVAudioSession.InterruptionOptions.init)
                Task { @MainActor in
                    switch type {
                    case .began: onEvent(.interrupted)
                    case .ended: onEvent(.ended(shouldResume: options?.contains(.shouldResume) == true))
                    default: break
                    }
                }
            },
            events.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in onEvent(.reset) }
            }
        ]
#endif
    }

    func stopWatching() {
        observers.forEach(events.removeObserver)
        observers = []
    }
}
