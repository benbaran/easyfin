import AVFoundation
import CinewispCore
import MediaPlayer

/// Connects playback to the lock screen, Control Center, and headphones.
@MainActor
final class PlaybackRemoteControls {
    private var artworkLoad: Task<Void, Never>?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private weak var player: AVPlayer?
    private var duration: Double?

    func start(
        player: AVPlayer,
        item: JellyfinItem,
        client: JellyfinClient,
        previousTrack: (@MainActor () -> Void)?,
        nextTrack: (@MainActor () -> Void)?
    ) {
        stop()
        self.player = player
        duration = item.runTimeTicks.map { Double($0) / 10_000_000 }
        let isMusic = item.type == "Audio"
        configureCommands()
        if isMusic {
            configureTrackCommands(previousTrack: previousTrack, nextTrack: nextTrack)
        } else {
            configureSkipCommands()
        }
        update(player: player)

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.name,
            MPMediaItemPropertyMediaType: (isMusic ? MPMediaType.music : .movie).rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1
        ]
        if let artist = item.nowPlayingArtist {
            info[MPMediaItemPropertyArtist] = artist
        }
        if isMusic, let album = item.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        artworkLoad?.cancel()
        loadArtwork(client: client, item: item)
    }

    /// Changes which songs the previous and next buttons lead to, without touching what's shown.
    func updateTracks(previous: (@MainActor () -> Void)?, next: (@MainActor () -> Void)?) {
        let center = MPRemoteCommandCenter.shared()
        for command in [center.previousTrackCommand, center.nextTrackCommand] {
            for (_, target) in commandTargets.filter({ $0.0 === command }) {
                command.removeTarget(target)
            }
            commandTargets.removeAll { $0.0 === command }
        }
        configureTrackCommands(previousTrack: previous, nextTrack: next)
    }

    func update(player: AVPlayer) {
        let center = MPNowPlayingInfoCenter.default()
        var info = center.nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(player.currentTime().seconds, 0)
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.timeControlStatus == .playing ? player.rate : 0
        center.nowPlayingInfo = info
        center.playbackState = player.timeControlStatus == .playing ? .playing : .paused
    }

    func stop() {
        artworkLoad?.cancel()
        artworkLoad = nil
        for (command, target) in commandTargets {
            command.removeTarget(target)
        }
        commandTargets.removeAll()
        player = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func configureCommands() {
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { [weak self] in
            self?.player?.play()
        }
        add(center.pauseCommand) { [weak self] in
            self?.player?.pause()
        }
        add(center.togglePlayPauseCommand) { [weak self] in
            guard let player = self?.player else { return }
            if player.timeControlStatus == .playing {
                player.pause()
            } else {
                player.play()
            }
        }
        commandTargets.append((
            center.changePlaybackPositionCommand,
            center.changePlaybackPositionCommand.addTarget { [weak self] event in
                guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                    return .commandFailed
                }
                Task { @MainActor in
                    self?.player?.seek(to: CMTime(seconds: event.positionTime, preferredTimescale: 1_000))
                }
                return .success
            }
        ))
        center.changePlaybackPositionCommand.isEnabled = true
    }

    private func configureSkipCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.previousTrackCommand.isEnabled = false
        center.nextTrackCommand.isEnabled = false
        add(center.skipBackwardCommand, interval: 30) { [weak self] in
            self?.seek(by: -30)
        }
        add(center.skipForwardCommand, interval: 30) { [weak self] in
            self?.seek(by: 30)
        }
    }

    /// Music shows previous and next buttons, which the system hides while skip buttons are on.
    private func configureTrackCommands(
        previousTrack: (@MainActor () -> Void)?,
        nextTrack: (@MainActor () -> Void)?
    ) {
        let center = MPRemoteCommandCenter.shared()
        center.skipBackwardCommand.isEnabled = false
        center.skipForwardCommand.isEnabled = false
        for (command, action) in [(center.previousTrackCommand, previousTrack), (center.nextTrackCommand, nextTrack)] {
            command.isEnabled = false
            if let action {
                add(command, action: action)
            }
        }
    }

    private func add(_ command: MPRemoteCommand, action: @escaping @MainActor () -> Void) {
        command.isEnabled = true
        commandTargets.append((
            command,
            command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
        ))
    }

    private func add(
        _ command: MPSkipIntervalCommand,
        interval: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) {
        command.isEnabled = true
        command.preferredIntervals = [NSNumber(value: interval)]
        commandTargets.append((
            command,
            command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
        ))
    }

    private func seek(by seconds: Double) {
        guard let player else { return }
        let current = player.currentTime().seconds
        player.seek(to: CMTime(
            seconds: max(0, min(current + seconds, duration ?? Double.infinity)),
            preferredTimescale: 1_000
        ))
    }

    private func loadArtwork(client: JellyfinClient, item: JellyfinItem) {
        artworkLoad = Task {
            let image: PlatformImage?
            if AppState.samples != nil {
                image = .symbol("play.rectangle.fill")
            } else if let data = try? await client.artworkData(for: item, maxWidth: 1200) {
                image = PlatformImage(data: data)
            } else {
                return
            }
            // Something else may be playing by now, or nothing.
            guard let image, !Task.isCancelled else {
                return
            }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }
}
