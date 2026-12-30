#if !os(tvOS)
import AVFoundation
import CinewispCore
import Foundation
import Observation

/// Saves videos on this iPhone or iPad, one after the other, and keeps going while the app is closed.
@MainActor
@Observable
final class DownloadsModel {
    static let sessionIdentifier = "io.github.benbaran.easyfin.downloads"
    /// Leaves the device enough room to keep working.
    private static let spareBytes: Int64 = 500_000_000

    /// Everyone's downloads on this device, in the order they were chosen.
    private var records: [DownloadRecord] = []
    /// Whether `records` holds what was saved. Until the device is first unlocked, the list can't be read.
    private var hasLoadedRecords = false
    var errorMessage: String?
    private(set) var usesCellular: Bool

    private let account: AccountModel
    private let defaults: UserDefaults
    private let store: DownloadStore
    private let progressStore: OfflineProgressStore
    private let copyStore: VideoCopyStore
    private let preferencesStore: PlaybackPreferencesStore
    private let configuration: URLSessionConfiguration
    /// How many seconds of video a file has, or `nil` when that can't be told. Tests supply their own.
    private let videoLength: @Sendable (URL) async -> Double?
    /// How much room the device has, or `nil` when it doesn't say. Tests supply their own.
    private let freeBytes: () -> Int64?
    private let events: AsyncStream<DownloadEvent>
    private let delegate: DownloadDelegate
    /// Created when it's needed, because it wakes the app when downloads finish.
    @ObservationIgnored private lazy var session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    private var transfers: [String: URLSessionDownloadTask] = [:]
    private var isStarting = false
    private var isSendingProgress = false
    private var backgroundWaiters: [CheckedContinuation<Void, Never>] = []

    /// Whether videos only look like they're arriving, because a made-up library has no files.
    private let isSimulated: Bool

    init(
        account: AccountModel,
        choices: SavedChoices,
        store: DownloadStore = .standard,
        configuration: URLSessionConfiguration = DownloadsModel.backgroundConfiguration,
        isSimulated: Bool = false,
        freeBytes: @escaping () -> Int64? = DownloadsModel.freeBytes,
        videoLength: @escaping @Sendable (URL) async -> Double? = { await DownloadsModel.length(of: $0) }
    ) {
        self.videoLength = videoLength
        self.account = account
        defaults = choices.defaults
        self.freeBytes = freeBytes
        self.store = store
        self.configuration = configuration
        self.isSimulated = isSimulated
        progressStore = OfflineProgressStore(defaults: choices.defaults)
        copyStore = choices.copies
        preferencesStore = choices.playback
        usesCellular = choices.defaults.bool(forKey: Self.cellularKey)
        let (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
        self.events = events
        delegate = DownloadDelegate(store: store, events: continuation)
        loadRecords()
        Task { [weak self] in
            for await event in events {
                await self?.handle(event)
            }
        }
    }

    private func loadRecords() {
        guard !hasLoadedRecords,
              let saved = Diagnostics.attempt("Reading downloads", in: .storage, store.load) else { return }
        records = saved
        hasLoadedRecords = true
        store.removeStrays(keeping: Set(saved.map(\.id)))
    }

    static var backgroundConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        // One at a time, so the first one chosen is ready first.
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.sessionSendsLaunchEvents = true
        return configuration
    }

    private static let cellularKey = "easyfin.downloadsUseCellular"

    // MARK: What's here

    /// The current person's downloads.
    var visible: [DownloadRecord] {
        guard let userID = account.session?.userID else { return [] }
        return records.filter { $0.userID == userID }
    }

    var finished: [DownloadRecord] { visible.filter { $0.state == .finished } }
    var watched: [DownloadRecord] { finished.filter { $0.item.userData?.played == true } }

    func record(for itemID: String) -> DownloadRecord? {
        visible.first { $0.item.id == itemID }
    }

    func pictureURL(for record: DownloadRecord) -> URL { store.pictureURL(for: record.id) }

    var isWaitingForWiFi: Bool {
        !isSimulated && !usesCellular && NetworkConditions.shared.isDataLimited
    }

    func size(of records: [DownloadRecord]) -> Int64 {
        records.map(\.receivedBytes).reduce(0, +)
    }

    // MARK: Choosing

    /// Adds videos that aren't here yet, in this order.
    func add(_ items: [JellyfinItem]) async {
        guard let userID = account.session?.userID else { return }
        loadRecords()
        do {
            if try await account.ask({ try await $0.canDownload() }) == false {
                errorMessage = "Your library doesn't allow downloads. The person who looks after it can turn them on."
                return
            }
        } catch {
            errorMessage = account.presentableMessage(for: error)
            return
        }
        for item in items where item.isDownloadable && record(for: item.id) == nil {
            records.append(DownloadRecord(item: item, userID: userID))
        }
        save()
        await startWaiting()
    }

    func addSeason(_ season: JellyfinItem) async {
        do {
            await add(try await episodes(in: season))
        } catch {
            errorMessage = account.presentableMessage(for: error)
        }
    }

    private func episodes(in season: JellyfinItem) async throws -> [JellyfinItem] {
        var episodes: [JellyfinItem] = []
        while true {
            let start = episodes.count
            let page = try await account.ask { try await $0.itemPage(parentID: season.id, startIndex: start, limit: 100) }
            episodes += page.items
            guard !page.items.isEmpty, episodes.count < page.totalRecordCount else { return episodes }
        }
    }

    func pause(_ record: DownloadRecord) {
        update(record.id) { $0.state = .paused }
        save()
        guard let transfer = transfers.removeValue(forKey: record.id) else { return }
        let store = store
        transfer.cancel { data in
            // Videos that the server converts can't continue halfway, so they have none and start again.
            if let data {
                store.write(data, to: store.resumeURL(for: record.id))
            }
        }
    }

    /// Continues a paused download, or tries a failed one again.
    func resume(_ record: DownloadRecord) async {
        update(record.id) { $0.state = .waiting }
        save()
        await startWaiting()
    }

    func remove(_ removed: [DownloadRecord]) {
        for record in removed {
            transfers.removeValue(forKey: record.id)?.cancel()
            store.remove(record.id)
        }
        let identifiers = Set(removed.map(\.id))
        records.removeAll { identifiers.contains($0.id) }
        save()
    }

    /// Someone left this device. Nobody else can open their downloads.
    func removeAll(exceptFor userIDs: [String]) {
        remove(records.filter { !userIDs.contains($0.userID) })
    }

    func setUsesCellular(_ isOn: Bool) async {
        usesCellular = isOn
        defaults.set(isOn, forKey: Self.cellularKey)
        // So does anything that would continue halfway.
        visible.filter { $0.state != .finished }.forEach { store.discardResumeData(for: $0.id) }
        // What's already under way keeps the rule it started with, so it starts again with the new one.
        for record in visible where [.waiting, .downloading].contains(record.state) {
            transfers.removeValue(forKey: record.id)?.cancel()
            update(record.id) { $0.state = .waiting }
        }
        await startWaiting()
    }

    // MARK: Moving files

    /// Picks up where the app left off, after it opens or someone else signs in.
    func restore() async {
        loadRecords()
        guard !isSimulated, records.contains(where: { $0.state == .waiting || $0.state == .downloading }) else { return }
        for task in await session.allTasks {
            guard let task = task as? URLSessionDownloadTask, let id = task.taskDescription, transfers[id] == nil else { continue }
            transfers[id] = task
        }
        for record in visible where record.state == .downloading && transfers[record.id] == nil {
            if store.hasVideo(for: record.id) {
                await finish(record.id)
            } else {
                update(record.id) { $0.state = .waiting }
            }
        }
        await startWaiting()
    }

    /// Hands every waiting video to the system, which continues with the next one even while the app is closed.
    private func startWaiting() async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        while let record = visible.first(where: { $0.state == .waiting && transfers[$0.id] == nil }) {
            if isSimulated {
                startSample(record)
                return
            }
            guard await start(record) else { return }
        }
    }

    /// - Returns: Whether to go on with the next one.
    private func start(_ record: DownloadRecord) async -> Bool {
        guard let client = account.client else { return false }
        do {
            let resumeURL = store.resumeURL(for: record.id)
            if let data = try? Data(contentsOf: resumeURL) {
                store.discardResumeData(for: record.id)
                if record.address == client.session.address {
                    begin(session.downloadTask(withResumeData: data), for: record.id)
                    return true
                }
            }
            let preferences = preferencesStore.load()
            let plan = try await client.downloadPlan(
                for: record.item,
                preferredCopyID: copyStore.copyID(for: record.item.id, userID: record.userID),
                languages: preferences.languages,
                expectedLanguages: preferences.languages.audio == nil ? ExpectedLanguages(
                    device: Locale.preferredLanguages,
                    account: (try? await client.accountLanguages()) ?? AccountLanguages()
                ) : nil,
                maxBitrate: preferences.videoQuality.downloadBitrate
            )
            guard hasRoom(for: plan.expectedBytes ?? 0) else {
                throw DownloadProblem.full
            }
            await saveExtras(for: record, plan: plan, client: client)
            // It may have been removed or paused meanwhile.
            guard records.first(where: { $0.id == record.id })?.state == .waiting else { return true }
            var request = plan.request
            request.allowsExpensiveNetworkAccess = usesCellular
            request.allowsConstrainedNetworkAccess = usesCellular
            update(record.id) {
                $0.expectedBytes = plan.expectedBytes
                $0.receivedBytes = 0
                $0.mediaSourceID = plan.mediaSourceID
                $0.expectedSeconds = plan.expectedSeconds
                $0.address = client.session.address
            }
            begin(session.downloadTask(with: request), for: record.id)
        } catch JellyfinClientError.notConnected, JellyfinClientError.transport {
            // It keeps waiting, and starts when the app opens again or the connection comes back.
            save()
            return false
        } catch {
            update(record.id) { $0.state = .failed }
            save()
            errorMessage = (error as? DownloadProblem)?.errorDescription ?? account.presentableMessage(for: error)
        }
        return true
    }

    private func begin(_ transfer: URLSessionDownloadTask, for id: String) {
        transfer.taskDescription = id
        transfers[id] = transfer
        save()
        transfer.resume()
    }

    nonisolated static func freeBytes() -> Int64? {
        let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private func hasRoom(for bytes: Int64) -> Bool {
        guard let free = freeBytes() else { return true }
        let promised = records.filter { transfers[$0.id] != nil }
            .map { max(0, ($0.expectedBytes ?? 0) - $0.receivedBytes) }
            .reduce(0, +)
        return bytes + promised + Self.spareBytes < free
    }

    /// Saves what the video's file doesn't include. It plays without them too.
    private func saveExtras(for record: DownloadRecord, plan: DownloadPlan, client: JellyfinClient) async {
        async let picture = try? client.artworkData(for: record.item, type: "Wide", maxWidth: 600)
        async let context = try? client.playbackContext(for: record.item.id)
        var subtitles: [DownloadedSubtitles] = []
        for track in plan.subtitles {
            guard let mediaSourceID = plan.mediaSourceID,
                  let data = try? await client.subtitleData(
                      itemID: record.item.id, mediaSourceID: mediaSourceID, index: track.index
                  ) else { continue }
            store.write(data, to: store.subtitlesURL(for: record.id, index: track.index))
            subtitles.append(track)
        }
        if let picture = await picture {
            store.write(picture, to: store.pictureURL(for: record.id))
        }
        let details = await context
        update(record.id) {
            $0.subtitles = subtitles
            $0.chapters = details?.chapters ?? []
            $0.segments = details?.segments ?? []
        }
    }

    private func handle(_ event: DownloadEvent) async {
        switch event {
        case .progress(let id, let received, let expected):
            guard transfers[id] != nil else { return }
            let isNew = records.first { $0.id == id }?.state == .waiting
            update(id) {
                $0.state = .downloading
                $0.receivedBytes = received
                if let expected {
                    $0.expectedBytes = expected
                }
            }
            if isNew {
                save()
            }
        case .finished(let id):
            await finish(id)
        case .failed(let id, let resumeData):
            transfers[id] = nil
            if let resumeData {
                store.write(resumeData, to: store.resumeURL(for: id))
            }
            update(id) { $0.state = .failed }
            save()
        case .interrupted(let id, let resumeData):
            restart(id, resumeData: resumeData)
        case .allDelivered:
            let waiters = backgroundWaiters
            backgroundWaiters = []
            waiters.forEach { $0.resume() }
        }
    }

    private func finish(_ id: String) async {
        transfers[id] = nil
        loadRecords()
        // Until the list can be read, the file waits for `restore`.
        guard hasLoadedRecords else { return }
        guard let record = records.first(where: { $0.id == id }) else {
            // It was removed in its last moments.
            store.remove(id)
            return
        }
        // While it's checked, it shouldn't look like one that still has to start.
        update(id) { $0.state = .downloading }
        let isComplete = await isComplete(record)
        // Someone may have removed it, or started it again, during the check.
        guard records.contains(where: { $0.id == id }), transfers[id] == nil else { return }
        if isComplete {
            update(id) {
                $0.state = .finished
                $0.receivedBytes = store.videoSize(for: id)
            }
        } else {
            store.removeVideo(for: id)
            update(id) { $0.state = .failed }
        }
        save()
    }

    /// When a server stops converting halfway, the file ends early without anything reporting a problem.
    private func isComplete(_ record: DownloadRecord) async -> Bool {
        guard let expected = record.expectedSeconds, let length = await videoLength(store.videoURL(for: record.id)) else { return true }
        // The stated length is often a little off.
        return expected - length <= max(1, min(30, expected * 0.05))
    }

    nonisolated static func length(of file: URL) async -> Double? {
        let seconds = try? await AVURLAsset(url: file).load(.duration).seconds
        return seconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private func restart(_ id: String, resumeData: Data?) {
        guard let state = records.first(where: { $0.id == id })?.state, [.waiting, .downloading].contains(state) else { return }
        transfers.removeValue(forKey: id)?.cancel()
        if let resumeData {
            store.write(resumeData, to: store.resumeURL(for: id))
        }
        update(id) { $0.state = .waiting }
        save()
        Task { await startWaiting() }
    }

    /// The system opened the app to say that downloads finished. It waits for this before closing it again.
    func finishBackgroundEvents() async {
        guard !isSimulated else { return }
        await withCheckedContinuation { waiter in
            backgroundWaiters.append(waiter)
            _ = session
        }
    }

    private func update(_ id: String, _ change: (inout DownloadRecord) -> Void) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        change(&records[index])
    }

    private func save() {
        // An empty list must never replace one that couldn't be read.
        guard hasLoadedRecords else { return }
        store.save(records)
    }

    /// Demo Mode has no files, so its downloads only look like they're arriving.
    private func startSample(_ record: DownloadRecord) {
        update(record.id) {
            $0.state = .downloading
            $0.expectedBytes = 900_000_000
        }
        Task {
            while let current = records.first(where: { $0.id == record.id }), current.state == .downloading {
                try? await Task.sleep(for: .milliseconds(500))
                update(record.id) {
                    guard $0.state == .downloading else { return }
                    $0.receivedBytes = min($0.receivedBytes + 50_000_000, 900_000_000)
                    if $0.receivedBytes == $0.expectedBytes {
                        $0.state = .finished
                    }
                }
            }
            await startWaiting()
        }
    }

    // MARK: Watched positions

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
                try await client.send(progress)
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
}

extension DownloadsModel: LocalVideos {
    func video(for item: JellyfinItem) -> LocalVideo? {
        guard let record = record(for: item.id), record.state == .finished, store.hasVideo(for: record.id) else { return nil }
        return LocalVideo(
            url: store.videoURL(for: record.id),
            mediaSourceID: record.mediaSourceID,
            subtitles: record.subtitles.map(\.track),
            context: PlaybackContext(chapters: record.chapters, segments: record.segments, trickplay: nil)
        )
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
            .filter { $0.seriesID == seriesID && order(item).lexicographicallyPrecedes(order($0)) }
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

enum DownloadProblem: LocalizedError {
    case full

    var errorDescription: String? {
        "There isn't enough space for this download. Remove some you've watched, or free up space in Settings, then try again."
    }
}

enum DownloadEvent: Sendable {
    case progress(id: String, received: Int64, expected: Int64?)
    case finished(id: String)
    case failed(id: String, resumeData: Data?)
    /// The system stopped it, such as when someone swiped the app away.
    case interrupted(id: String, resumeData: Data?)
    /// The system has nothing more to tell.
    case allDelivered
}

/// Hears from the system on its own thread. A finished file must be moved before the system deletes it.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let store: DownloadStore
    private let events: AsyncStream<DownloadEvent>.Continuation
    private let lock = NSLock()
    private var lastReports: [String: Date] = [:]

    init(store: DownloadStore, events: AsyncStream<DownloadEvent>.Continuation) {
        self.store = store
        self.events = events
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription else { return }
        let isDue = lock.withLock {
            // The system reports many times a second, more than anyone can see.
            if let last = lastReports[id], last.timeIntervalSinceNow > -0.5 { return false }
            lastReports[id] = .now
            return true
        }
        guard isDue else { return }
        events.yield(.progress(
            id: id,
            received: totalBytesWritten,
            expected: totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
        ))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            Diagnostics.record("Downloading a video", in: .playback, error: JellyfinClientError.requestFailed(status))
            events.yield(.failed(id: id, resumeData: nil))
            return
        }
        do {
            try store.keep(location, for: id)
            events.yield(.finished(id: id))
        } catch {
            Diagnostics.record("Keeping a download", in: .storage, error: error)
            events.yield(.failed(id: id, resumeData: nil))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let id = task.taskDescription else { return }
        if (error as? URLError)?.code == .cancelled {
            // Without a reason, someone paused or removed it.
            if (error as NSError).userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil {
                events.yield(.interrupted(id: id, resumeData: (error as? URLError)?.downloadTaskResumeData))
            }
            return
        }
        Diagnostics.record("Downloading a video", in: .playback, error: error)
        events.yield(.failed(id: id, resumeData: (error as? URLError)?.downloadTaskResumeData))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        events.yield(.allDelivered)
    }
}
#endif
