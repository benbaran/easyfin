import CinewispCore

/// Tells the library what plays and how far the viewer got. Everything waits until the library knows that the video
/// started, because a report about something that it doesn't know gets lost.
@MainActor
final class PlaybackReports {
    private var started: Task<Void, Never>?
    /// Finishes once the library knows where playback stopped.
    private(set) var stopped: Task<Void, Never>?
    private var pauseReports: Task<Void, Never>?
    /// Whether the library hears that a paused video is still wanted.
    var keepsPausedVideoReady: Bool { pauseReports != nil }
    private weak var localVideos: (any LocalVideos)?

    init(localVideos: (any LocalVideos)?) {
        self.localVideos = localVideos
    }

    func start(_ plan: PlaybackPlan, to client: JellyfinClient) {
        started = Task {
            try? await client.reportPlaybackStarted(plan)
        }
    }

    /// - Parameter saved: The place that this device saved too, if the video is a download.
    func progress(_ plan: PlaybackPlan, at seconds: Double, isPaused: Bool, saved: OfflineProgress?, to client: JellyfinClient) {
        Task { [started, weak localVideos] in
            await started?.value
            do {
                try await client.reportPlaybackProgress(plan, positionTicks: Ticks.count(in: seconds), isPaused: isPaused)
                // The server only marks a video as watched once it stops.
                if let saved, !saved.isPlayed {
                    localVideos?.serverKnows(saved)
                }
            } catch {
                // A download's place is sent later. Another video reports again in a moment.
            }
        }
    }

    func stop(_ plan: PlaybackPlan, at ticks: Int64, hasFailed: Bool, saved: OfflineProgress?, to client: JellyfinClient) {
        stopped = Task { [started, weak localVideos] in
            await started?.value
            do {
                try await client.reportPlaybackStopped(plan, positionTicks: ticks, failed: hasFailed)
                if let saved {
                    localVideos?.serverKnows(saved)
                }
            } catch {
                // A download's place is sent later. For other videos, nothing can be done now.
            }
        }
    }

    /// The library only knows about the file, so the whole title needs its own place.
    func settle(_ part: JellyfinItem, at ticks: Int64, to client: JellyfinClient) {
        stopped = Task { [stopped] in
            await stopped?.value
            try? await client.settle(part, stoppedAt: ticks)
        }
    }

    /// The same video is about to open in another way.
    func interrupt(_ plan: PlaybackPlan, at ticks: Int64, to client: JellyfinClient) async {
        await started?.value
        try? await client.reportPlaybackStopped(plan, positionTicks: ticks)
    }

    /// The server throws a converted video away after a minute without news, and would have to start over. The player
    /// says nothing while it's paused.
    /// - Parameter report: Returns `false` once nobody waits for the video anymore.
    func keepPausedVideoReady(every pause: Duration, _ report: @escaping @MainActor () -> Bool) {
        guard pauseReports == nil else { return }
        pauseReports = Task {
            // Nobody comes back soon after that long, and the server needs its room.
            for _ in 0..<120 {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled, report() else { return }
            }
        }
    }

    func endPause() {
        pauseReports?.cancel()
        pauseReports = nil
    }
}
