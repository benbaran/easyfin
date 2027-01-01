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
    private var tasks: [String: URLSessionDownloadTask] = [:]
    /// Paused downloads whose place is still being saved.
    private var pausing: [String: Task<Void, Never>] = [:]
    private var backgroundWaiters: [CheckedContinuation<Void, Never>] = []

    init(store: DownloadStore, configuration: URLSessionConfiguration = SystemTransfers.backgroundConfiguration) {
        self.store = store
        self.configuration = configuration
        let (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
        self.events = events
        delegate = DownloadDelegate(store: store, events: continuation)
    }

    nonisolated static var backgroundConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        // One at a time, so the first one chosen is ready first.
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.sessionSendsLaunchEvents = true
        return configuration
    }

    func isMoving(_ id: String) -> Bool { tasks[id] != nil }

    func begin(_ request: URLRequest, for id: String) {
        begin(session.downloadTask(with: request), for: id)
    }

    func begin(resuming data: Data, for id: String) {
        begin(session.downloadTask(withResumeData: data), for: id)
    }

    private func begin(_ task: URLSessionDownloadTask, for id: String) {
        task.taskDescription = id
        tasks[id] = task
        task.resume()
    }

    func pause(_ id: String) {
        guard let task = tasks.removeValue(forKey: id) else { return }
        pausing[id] = Task { [store] in
            // Videos that the server converts can't continue halfway, so they have none and start again.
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
    }

    func forget(_ id: String) {
        tasks[id] = nil
    }

    func findEarlier() async {
        for task in await session.allTasks {
            guard let task = task as? URLSessionDownloadTask, let id = task.taskDescription, tasks[id] == nil else { continue }
            tasks[id] = task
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
