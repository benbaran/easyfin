#if !os(tvOS)
import CinewispCore
import Foundation

/// Moves the files of downloads. `DownloadsModel` decides which ones, and keeps the list.
@MainActor
protocol DownloadTransfers: AnyObject {
    /// What happened to each file, in order.
    var events: AsyncStream<DownloadEvent> { get }

    func isMoving(_ id: String) -> Bool
    func begin(_ request: URLRequest, for id: String)
    /// Begins a video in pieces, or continues one. `request` says how to ask for each.
    func begin(_ pieces: DownloadPieces, like request: URLRequest, for id: String) throws
    /// Continues a file that was paused or interrupted.
    func begin(resuming data: Data, for id: String)
    /// Stops for now. What's needed to continue is saved with the download.
    func pause(_ id: String)
    /// Waits until what a paused file needs to continue is saved.
    func finishPausing(_ id: String) async
    func cancel(_ id: String)
    /// The file arrived or failed, so nothing moves anymore.
    func forget(_ id: String)
    /// Finds what the system kept moving while the app was closed.
    func findEarlier() async
    /// Waits until the system told everything that happened while the app was closed.
    func finishBackgroundEvents() async
    func allDelivered()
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

/// The system moves the files, one at a time, even while the app is closed.
@MainActor
final class SystemTransfers: DownloadTransfers {
    nonisolated static let sessionIdentifier = "io.github.benbaran.easyfin.downloads"

    let events: AsyncStream<DownloadEvent>
    private let store: DownloadStore
    private let configuration: URLSessionConfiguration
    private let delegate: DownloadDelegate
    /// Created when it's needed, because it wakes the app when downloads finish.
    private lazy var session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private var tasks: [String: URLSessionDownloadTask] = [:]
    /// Videos that come in pieces, each with its current attempt.
    private var attempts: [String: String] = [:]
    /// Hands over the pieces of one video after the other, so the library only converts one at a time.
    private var queueing: Task<Void, Never>?
    /// Paused downloads whose place is still being saved.
    private var pausing: [String: Task<Void, Never>] = [:]
    private var backgroundWaiters: [CheckedContinuation<Void, Never>] = []

    init(store: DownloadStore, configuration: URLSessionConfiguration = SystemTransfers.backgroundConfiguration) {
        self.store = store
        self.configuration = configuration
        let (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
        self.events = events
        self.continuation = continuation
        delegate = DownloadDelegate(store: store, events: continuation)
    }

    nonisolated static var backgroundConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        // One at a time, so the first one chosen is ready first.
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.sessionSendsLaunchEvents = true
        return configuration
    }

    func isMoving(_ id: String) -> Bool { tasks[id] != nil || attempts[id] != nil }

    func begin(_ request: URLRequest, for id: String) {
        begin(session.downloadTask(with: request), for: id)
    }

    func begin(resuming data: Data, for id: String) {
        begin(session.downloadTask(withResumeData: data), for: id)
    }

    func begin(_ pieces: DownloadPieces, like request: URLRequest, for id: String) throws {
        let attempt = UUID().uuidString
        let missing = try store.begin(pieces, attempt: attempt, for: id)
        attempts[id] = attempt
        guard !missing.isEmpty else {
            // The app ended right after the last one arrived.
            continuation.yield(.finished(id: id))
            return
        }
        // A long film has more than a thousand, which takes the system a moment.
        queueing = Task.detached { [session, queueing] in
            await queueing?.value
            for index in missing {
                guard await self.attempts[id] == attempt else { return }
                var request = request
                request.url = pieces.addresses[index]
                let task = session.downloadTask(with: request)
                task.taskDescription = PieceName(id: id, attempt: attempt, index: index).text
                task.resume()
            }
        }
    }

    /// What arrived stays, and a later attempt goes on from there.
    private func stopPieces(_ id: String) -> Task<Void, Never>? {
        guard let attempt = attempts.removeValue(forKey: id) else { return nil }
        return Task { [session, queueing] in
            await queueing?.value
            let pieces = await session.allTasks.compactMap { task in
                PieceName(task.taskDescription).flatMap { $0.id == id && $0.attempt == attempt ? (task: task, index: $0.index) : nil }
            }
            // The last one first. Otherwise, the next one would start whenever the one on its way ends.
            for piece in pieces.sorted(by: { $0.index > $1.index }) {
                piece.task.cancel()
            }
        }
    }

    private func begin(_ task: URLSessionDownloadTask, for id: String) {
        task.taskDescription = id
        tasks[id] = task
        task.resume()
    }

    func pause(_ id: String) {
        if let stopping = stopPieces(id) {
            pausing[id] = stopping
            return
        }
        guard let task = tasks.removeValue(forKey: id) else { return }
        pausing[id] = Task { [store] in
            // A converted video in a single file can't continue halfway, so it has none and starts again.
            if let data = await task.cancelByProducingResumeData() {
                store.write(data, to: store.resumeURL(for: id))
            }
        }
    }

    func finishPausing(_ id: String) async {
        await pausing.removeValue(forKey: id)?.value
    }

    func cancel(_ id: String) {
        tasks.removeValue(forKey: id)?.cancel()
        _ = stopPieces(id)
    }

    func forget(_ id: String) {
        tasks[id] = nil
        // The others are of no use once one of them failed.
        _ = stopPieces(id)
    }

    func findEarlier() async {
        var pieces: [String: [PieceName]] = [:]
        for task in await session.allTasks {
            if let name = PieceName(task.taskDescription) {
                pieces[name.id, default: []].append(name)
            } else if let task = task as? URLSessionDownloadTask, let id = task.taskDescription, tasks[id] == nil {
                tasks[id] = task
            }
        }
        for (id, names) in pieces where attempts[id] == nil {
            guard let attempt = names.first?.attempt else { continue }
            attempts[id] = attempt
            // The app may have ended before the system had all of them. Then it asks for the rest again.
            if !store.lacksOnly(Set(names.map(\.index)), attempt: attempt, for: id) {
                await stopPieces(id)?.value
            }
        }
    }

    func finishBackgroundEvents() async {
        await withCheckedContinuation { waiter in
            backgroundWaiters.append(waiter)
            _ = session
        }
    }

    func allDelivered() {
        let waiters = backgroundWaiters
        backgroundWaiters = []
        waiters.forEach { $0.resume() }
    }
}

/// What a piece is called while the system moves it, which is all that's left after the app was closed.
private struct PieceName {
    let id: String
    let attempt: String
    let index: Int

    init(id: String, attempt: String, index: Int) {
        self.id = id
        self.attempt = attempt
        self.index = index
    }

    init?(_ text: String?) {
        guard let parts = text?.split(separator: "\n"), parts.count == 3, let index = Int(parts[2]) else { return nil }
        self.init(id: String(parts[0]), attempt: String(parts[1]), index: index)
    }

    var text: String { "\(id)\n\(attempt)\n\(index)" }
}

/// Hears from the system on its own thread. A finished file must be moved before the system deletes it.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let store: DownloadStore
    private let events: AsyncStream<DownloadEvent>.Continuation
    private let lock = NSLock()
    private var lastReports: [String: Date] = [:]
    /// When one piece fails, so do the others. Once is enough to hear.
    private var endedAttempts: Set<String> = []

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
        guard let id = downloadTask.taskDescription, PieceName(id) == nil, isReportDue(for: id) else { return }
        events.yield(.progress(
            id: id,
            received: totalBytesWritten,
            expected: totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
        ))
    }

    /// The system reports many times a second, more than anyone can see.
    private func isReportDue(for id: String) -> Bool {
        lock.withLock {
            if let last = lastReports[id], last.timeIntervalSinceNow > -0.5 { return false }
            lastReports[id] = .now
            return true
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let name = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            Diagnostics.record("Downloading a video", in: .playback, error: JellyfinClientError.requestFailed(status))
            report(.failed(id: PieceName(name)?.id ?? name, resumeData: nil), from: name)
            return
        }
        do {
            if let piece = PieceName(name) {
                try keep(location, as: piece)
            } else {
                try store.keep(location, for: name)
                events.yield(.finished(id: name))
            }
        } catch {
            Diagnostics.record("Keeping a download", in: .storage, error: error)
            report(.failed(id: PieceName(name)?.id ?? name, resumeData: nil), from: name)
        }
    }

    private func keep(_ file: URL, as piece: PieceName) throws {
        guard let received = try store.keepPiece(file, index: piece.index, attempt: piece.attempt, for: piece.id) else { return }
        if received.isComplete {
            events.yield(.finished(id: piece.id))
        } else if received.share > 0, isReportDue(for: piece.id) {
            // Nobody knows the size of a converted video before it's done, but how long it plays is certain.
            events.yield(.progress(id: piece.id, received: received.bytes, expected: Int64(Double(received.bytes) / received.share)))
        }
    }

    private func report(_ event: DownloadEvent, from name: String) {
        if let attempt = PieceName(name)?.attempt, !lock.withLock({ endedAttempts.insert(attempt).inserted }) { return }
        events.yield(event)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let name = task.taskDescription else { return }
        let id = PieceName(name)?.id ?? name
        // A piece is so short that it simply comes again.
        let resumeData = PieceName(name) == nil ? (error as? URLError)?.downloadTaskResumeData : nil
        if (error as? URLError)?.code == .cancelled {
            // Without a reason, someone paused or removed it.
            if (error as NSError).userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil {
                report(.interrupted(id: id, resumeData: resumeData), from: name)
            }
            return
        }
        Diagnostics.record("Downloading a video", in: .playback, error: error)
        report(.failed(id: id, resumeData: resumeData), from: name)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        events.yield(.allDelivered)
    }
}
#endif
