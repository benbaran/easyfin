#if !os(tvOS)
import AVFoundation
import CinewispCore
import Foundation
import Observation

/// Saves videos on this device, one after the other, and keeps going while the app is closed.
@MainActor
@Observable
final class DownloadsModel {
    /// Leaves the device enough room to keep working.
    private static let spareBytes: Int64 = 500_000_000

    /// Everyone's downloads on this device, in the order they were chosen.
    private(set) var records: [DownloadRecord] = []
    /// Whether `records` holds what was saved. Until the device is first unlocked, the list can't be read.
    private var hasLoadedRecords = false
    var errorMessage: String?
    private(set) var usesCellular: Bool

    let account: AccountModel
    private let defaults: UserDefaults
    let store: DownloadStore
    let progressStore: OfflineProgressStore
    private let copyStore: VideoCopyStore
    private let preferencesStore: PlaybackPreferencesStore
    private let transfers: any DownloadTransfers
    /// How many seconds of video a file has, or `nil` when that can't be told. Tests supply their own.
    private let videoLength: @Sendable (URL) async -> Double?
    /// How much room the device has, or `nil` when it doesn't say. Tests supply their own.
    private let freeBytes: () -> Int64?
    private var isStarting = false
    /// Paused videos that went on over the connection they had. It may have ended without anyone noticing.
    private var heldIDs: Set<String> = []
    var isSendingProgress = false

    init(
        account: AccountModel,
        choices: SavedChoices,
        store: DownloadStore,
        transfers: any DownloadTransfers,
        freeBytes: @escaping () -> Int64? = DownloadsModel.freeBytes,
        videoLength: @escaping @Sendable (URL) async -> Double? = { await DownloadsModel.length(of: $0) }
    ) {
        self.videoLength = videoLength
        self.account = account
        defaults = choices.defaults
        self.freeBytes = freeBytes
        self.store = store
        self.transfers = transfers
        progressStore = OfflineProgressStore(defaults: choices.defaults)
        copyStore = choices.copies
        preferencesStore = choices.playback
        usesCellular = choices.defaults.bool(forKey: Self.cellularKey)
        loadRecords()
        Task { [weak self, events = transfers.events] in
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
        !usesCellular && NetworkConditions.shared.isDataLimited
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
        transfers.pause(record.id)
    }

    /// Continues a paused download, or tries a failed one again.
    func resume(_ record: DownloadRecord) async {
        update(record.id) { $0.state = .waiting }
        save()
        await startWaiting()
    }

    func remove(_ removed: [DownloadRecord]) {
        for record in removed {
            transfers.cancel(record.id)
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
        for record in visible where [.waiting, .downloading, .paused].contains(record.state) {
            transfers.cancel(record.id)
            if record.state != .paused {
                update(record.id) { $0.state = .waiting }
            }
        }
        await startWaiting()
    }

    // MARK: Moving files

    /// Picks up where the app left off, after it opens or someone else signs in.
    func restore() async {
        loadRecords()
        guard records.contains(where: { [.waiting, .downloading, .paused].contains($0.state) }) else { return }
        await transfers.findEarlier()
        for record in visible where record.state == .downloading && !transfers.isMoving(record.id) {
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
        while let record = visible.first(where: { $0.state == .waiting && !transfers.isMoving($0.id) }) {
            guard await start(record) else { return }
        }
    }

    /// - Returns: Whether to go on with the next one.
    private func start(_ record: DownloadRecord) async -> Bool {
        guard let client = account.client else { return false }
        do {
            guard await !continueHalfway(record, from: client.session.address), isWaiting(record.id) else { return true }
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
            guard isWaiting(record.id) else { return true }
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
            transfers.begin(request, for: record.id)
            save()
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

    /// - Returns: Whether the rest of the file is on its way. Only the place it came from can send that.
    private func continueHalfway(_ record: DownloadRecord, from address: URL) async -> Bool {
        let isMoving = await transfers.continueHeld(record.id)
        guard isWaiting(record.id) else {
            // It was paused again, or removed, meanwhile.
            if isMoving, records.contains(where: { $0.id == record.id }) {
                transfers.pause(record.id)
            } else {
                transfers.cancel(record.id)
            }
            return false
        }
        let resumeData = try? Data(contentsOf: store.resumeURL(for: record.id))
        store.discardResumeData(for: record.id)
        guard record.address == address else {
            transfers.cancel(record.id)
            return false
        }
        if isMoving {
            heldIDs.insert(record.id)
        } else if let resumeData {
            transfers.begin(resuming: resumeData, for: record.id)
        } else {
            return false
        }
        save()
        return true
    }

    private func isWaiting(_ id: String) -> Bool {
        records.first { $0.id == id }?.state == .waiting
    }

    nonisolated static func freeBytes() -> Int64? {
        let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private func hasRoom(for bytes: Int64) -> Bool {
        guard let free = freeBytes() else { return true }
        let promised = records.filter { transfers.isMoving($0.id) }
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
            guard transfers.isMoving(id) else {
                transfers.pauseAgain(id)
                return
            }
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
            fail(id, resumeData: resumeData)
        case .interrupted(let id, let resumeData):
            transfers.forget(id)
            restart(id, resumeData: resumeData)
        case .allDelivered(let session):
            transfers.allDelivered(by: session)
        }
    }

    private func fail(_ id: String, resumeData: Data?) {
        transfers.forget(id)
        if let resumeData {
            store.write(resumeData, to: store.resumeURL(for: id))
        }
        let wasHeld = heldIDs.remove(id) != nil
        // The connection of a paused video can end at any time. That only matters once it continues.
        guard records.first(where: { $0.id == id })?.state != .paused else { return }
        if wasHeld {
            restart(id, resumeData: resumeData)
        } else {
            update(id) { $0.state = .failed }
            save()
        }
    }

    private func finish(_ id: String) async {
        transfers.forget(id)
        heldIDs.remove(id)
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
        guard records.contains(where: { $0.id == id }), !transfers.isMoving(id) else { return }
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
        transfers.cancel(id)
        if let resumeData {
            store.write(resumeData, to: store.resumeURL(for: id))
        }
        update(id) { $0.state = .waiting }
        save()
        Task { await startWaiting() }
    }

    /// The system opened the app to say that downloads finished. It waits for this before closing it again.
    func finishBackgroundEvents(of session: String) async {
        await transfers.finishBackgroundEvents(of: session)
    }

    func update(_ id: String, _ change: (inout DownloadRecord) -> Void) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        change(&records[index])
    }

    func save() {
        // An empty list must never replace one that couldn't be read.
        guard hasLoadedRecords else { return }
        store.save(records)
    }
}

enum DownloadProblem: LocalizedError {
    case full

    var errorDescription: String? {
        "There isn't enough space for this download. Remove some you've watched, or free up space in "
            + "\(ClientIdentity.settingsName), then try again."
    }
}
#endif
