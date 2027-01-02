#if !os(tvOS)
import CinewispCore
import Foundation

/// Plays what's here, and keeps watched positions the same as the server's.
extension DownloadsModel: LocalVideos {
    /// Something was marked or watched here. Downloads show the same.
    func apply(_ change: ItemChange) {
        guard let record = record(for: change.itemID) else { return }
        update(record.id) { $0.update(change.userData) }
        save()
    }

    /// Sends places that the server missed, and learns what was watched on other devices.
    func sync() async {
        guard !isSendingProgress, let client = account.client else { return }
        isSendingProgress = true
        defer { isSendingProgress = false }
        for progress in progressStore.pending(for: client.session.userID) {
            do {
                if try await client.send(progress) != nil, let part = record(for: progress.itemID)?.item, part.part != nil {
                    try await client.settle(part, stoppedAt: progress.isPlayed ? part.runTimeTicks ?? 0 : progress.positionTicks)
                }
                progressStore.remove(progress)
            } catch JellyfinClientError.requestFailed(404) {
                // It's no longer in the library.
                progressStore.remove(progress)
            } catch {
                // The server still can't be reached, so the rest waits too.
                return
            }
        }
        for record in finished {
            do {
                if let userData = try await account.ask({ try await $0.item(id: record.item.id).userData }), userData != record.item.userData {
                    apply(ItemChange(itemID: record.item.id, userData: userData))
                }
            } catch JellyfinClientError.requestFailed(404) {
                // It's no longer in the library, but the others still are.
                continue
            } catch {
                return
            }
        }
    }

    func video(for item: JellyfinItem) -> LocalVideo? {
        guard let record = record(for: item.id), record.state == .finished, store.hasVideo(for: record.id) else { return nil }
        return LocalVideo(
            url: store.videoURL(for: record.id),
            mediaSourceID: record.mediaSourceID,
            subtitles: record.subtitles.map(\.track),
            context: PlaybackContext(chapters: record.chapters, segments: record.segments, trickplay: nil)
        )
    }

    func parts(of item: JellyfinItem) -> [JellyfinItem] {
        finished.map(\.item).filter { $0.titleID == item.titleID }.sorted { ($0.part?.number ?? 0) < ($1.part?.number ?? 0) }
    }

    func subtitles(for item: JellyfinItem, index: Int) async -> SubtitleCues? {
        guard let record = record(for: item.id) else { return nil }
        let url = store.subtitlesURL(for: record.id, index: index)
        return await Task.detached {
            (try? String(contentsOf: url, encoding: .utf8)).map { SubtitleCues($0) }
        }.value
    }

    /// Without a connection, the next episode is the next one that's here.
    func nextEpisode(after item: JellyfinItem) -> JellyfinItem? {
        guard item.type == "Episode", let seriesID = item.seriesID else { return nil }
        func order(_ item: JellyfinItem) -> [Int] { [item.parentIndexNumber ?? 0, item.indexNumber ?? 0] }
        return finished.map(\.item)
            .filter { $0.seriesID == seriesID && ($0.part?.number ?? 1) == 1 && order(item).lexicographicallyPrecedes(order($0)) }
            .min { order($0).lexicographicallyPrecedes(order($1)) }
    }

    func stopped(itemID: String, at seconds: Double) -> OfflineProgress? {
        guard let id = record(for: itemID)?.id else { return nil }
        update(id) { $0.stop(at: seconds) }
        save()
        guard let record = record(for: itemID), let userData = record.item.userData else { return nil }
        let position = userData.playbackPositionTicks ?? 0
        let progress = OfflineProgress(
            itemID: itemID,
            userID: record.userID,
            positionTicks: position,
            isPlayed: userData.played == true && position == 0
        )
        // Saved first: the app may be closed before the server answers.
        progressStore.add(progress)
        return progress
    }

    func serverKnows(_ progress: OfflineProgress) {
        progressStore.remove(progress)
    }
}
#endif
