import AVFoundation

/// Everything the system's player says about one video, until it stops.
@MainActor
final class PlayerObservers {
    enum Event {
        case ended
        /// Without this, a video that breaks off only looks paused.
        case failed((any Error)?)
        case statusChanged
        case movedToAnotherScreen
    }

    private var statusObservers: [NSKeyValueObservation] = []
    private var endObservers: [any NSObjectProtocol] = []
    private var timeObservers: [(player: AVPlayer, token: Any)] = []

    func watch(_ player: AVPlayer, onEvent: @escaping @MainActor (Event, AVPlayer) async -> Void) {
        endObservers = [
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak player] _ in
                Task { @MainActor in
                    guard let player else { return }
                    await onEvent(.ended, player)
                }
            },
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: player.currentItem,
                queue: .main
            ) { [weak player] notification in
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                Task { @MainActor in
                    guard let player else { return }
                    await onEvent(.failed(error), player)
                }
            }
        ]
        statusObservers = [
            player.observe(\.timeControlStatus, options: [.initial, .new]) { player, _ in
                Task { @MainActor in await onEvent(.statusChanged, player) }
            },
            player.observe(\.isExternalPlaybackActive, options: [.new]) { player, _ in
                Task { @MainActor in await onEvent(.movedToAnotherScreen, player) }
            }
        ]
        if let item = player.currentItem {
            statusObservers.append(item.observe(\.status, options: [.initial, .new]) { [weak player] item, _ in
                guard item.status == .failed else { return }
                let error = item.error
                Task { @MainActor in
                    guard let player else { return }
                    await onEvent(.failed(error), player)
                }
            })
        }
    }

    /// Reports the player's place again and again while it plays.
    func watchTime(of player: AVPlayer, every seconds: Double, onTime: @escaping @MainActor (Double, AVPlayer) async -> Void) {
        let token = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: seconds, preferredTimescale: 1),
            queue: .main
        ) { [weak player] time in
            Task { @MainActor in
                guard let player else { return }
                await onTime(time.seconds, player)
            }
        }
        timeObservers.append((player, token))
    }

    func stop() {
        statusObservers.forEach { $0.invalidate() }
        endObservers.forEach(NotificationCenter.default.removeObserver)
        timeObservers.forEach { $0.player.removeTimeObserver($0.token) }
        statusObservers = []
        endObservers = []
        timeObservers = []
    }
}
