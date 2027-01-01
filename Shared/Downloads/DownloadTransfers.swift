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
    /// Stops for now, keeping what already arrived.
    func pause(_ id: String)
    /// A paused file still arrives. Rarely, the system doesn't notice that it should stop.
    func pauseAgain(_ id: String)
    /// Continues a file that `pause` held, and waits until what's needed for any other is saved.
    /// - Returns: Whether the file is moving again.
    func continueHeld(_ id: String) async -> Bool
    func cancel(_ id: String)
    /// The file arrived or failed, so nothing moves anymore.
    func forget(_ id: String)
    /// Finds what the system kept moving while the app was closed.
    func findEarlier() async
    /// Waits until the system told everything that happened in one of its sessions while the app was closed.
    func finishBackgroundEvents(of session: String) async
    func allDelivered(by session: String)
}

enum DownloadEvent: Sendable {
    case progress(id: String, received: Int64, expected: Int64?)
    case finished(id: String)
    case failed(id: String, resumeData: Data?)
    /// The system stopped it, such as when someone swiped the app away.
    case interrupted(id: String, resumeData: Data?)
    /// The system has nothing more to tell about this session.
    case allDelivered(session: String)
}

/// The system moves the files, one at a time, even while the app is closed.
///
/// A paused video can keep its connection, and then no other video gets through its session. So there are several: the
/// first does everything, until something in it is paused and the others take the next one.
@MainActor
final class SystemTransfers: DownloadTransfers {
    nonisolated private static let sessionIdentifier = "io.github.benbaran.easyfin.downloads"
    private static let sessionCount = 4

    let events: AsyncStream<DownloadEvent>
    private let store: DownloadStore
    private let makeConfiguration: (Int) -> URLSessionConfiguration
    private let report: AsyncStream<DownloadEvent>.Continuation
    private let delegate: DownloadDelegate
    /// Created when they're needed, because they wake the app when downloads finish.
    private lazy var sessions = (0..<Self.sessionCount).map {
        URLSession(configuration: makeConfiguration($0), delegate: delegate, delegateQueue: nil)
    }
    private var tasks: [String: URLSessionDownloadTask] = [:]
    /// Which session each task belongs to.
    private var places: [String: Int] = [:]
    /// Paused downloads whose place is still being written down.
    private var saving: [String: Task<Void, Never>] = [:]
    /// When each paused task was last told to stop.
    private var stops: [String: ContinuousClock.Instant] = [:]
    private var backgroundWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    /// Sessions that told everything before anyone waited for it.
    private var delivered: Set<String> = []

    init(store: DownloadStore, configuration: @escaping (Int) -> URLSessionConfiguration = SystemTransfers.backgroundConfiguration) {
        self.store = store
        makeConfiguration = configuration
        (events, report) = AsyncStream<DownloadEvent>.makeStream()
        delegate = DownloadDelegate(store: store, events: report)
    }

    nonisolated static func isSession(_ identifier: String) -> Bool { identifier.hasPrefix(sessionIdentifier) }

    /// The first keeps the name it always had, so an update finds the downloads that are under way.
    nonisolated private static func backgroundConfiguration(_ number: Int) -> URLSessionConfiguration {
        let identifier = number == 0 ? sessionIdentifier : "\(sessionIdentifier).\(number)"
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        // One at a time, so the first one chosen is ready first.
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.sessionSendsLaunchEvents = true
        return configuration
    }

    func isMoving(_ id: String) -> Bool {
        tasks[id].map { $0.state != .suspended } ?? false
    }

    func begin(_ request: URLRequest, for id: String) {
        begin(for: id) { $0.downloadTask(with: request) }
    }

    func begin(resuming data: Data, for id: String) {
        begin(for: id) { $0.downloadTask(withResumeData: data) }
    }

    private func begin(for id: String, _ makeTask: (URLSession) -> URLSessionDownloadTask) {
        let place = sessions.indices.first { !isHolding($0) } ?? 0
        let task = makeTask(sessions[place])
        task.taskDescription = id
        tasks[id] = task
        places[id] = place
        task.resume()
    }

    private func isHolding(_ place: Int) -> Bool {
        tasks.contains { $0.value.state == .suspended && places[$0.key] == place }
    }

    func pause(_ id: String) {
        guard let task = tasks[id] else { return }
        // A server can't send a video it converts from the middle, so the connection stays open for the rest. One session
        // always stays free for other videos.
        let hasRoom = sessions.indices.filter(isHolding).count < Self.sessionCount - 1
        if hasRoom, task.countOfBytesReceived > 0, !Self.canContinueLater(task.response) {
            task.suspend()
            stops[id] = .now
            moveOthers(behind: id)
            return
        }
        tasks[id] = nil
        saving[id] = Task { [store] in
            if let data = await task.cancelByProducingResumeData() {
                store.write(data, to: store.resumeURL(for: id))
            }
        }
    }

    func pauseAgain(_ id: String) {
        // What arrived just before it stopped is reported a little late.
        guard let task = tasks[id], stops[id].map({ $0.duration(to: .now) > .seconds(1) }) ?? true else { return }
        // Stopping it twice in a row changes nothing.
        task.resume()
        task.suspend()
        stops[id] = .now
    }

    /// The videos behind a paused one would wait for it. They start over somewhere else, before anything of them arrived.
    private func moveOthers(behind id: String) {
        let others = tasks.filter { other, task in
            other != id && places[other] == places[id] && task.state == .running
                && (task.response == nil || Self.canContinueLater(task.response))
        }
        others.keys.forEach { tasks[$0] = nil }
        Task { [report] in
            for (other, task) in others.sorted(by: { $0.value.taskIdentifier < $1.value.taskIdentifier }) {
                report.yield(.interrupted(id: other, resumeData: await task.cancelByProducingResumeData()))
            }
        }
    }

    /// Whether the server can send the rest of a file by itself, even days later.
    private static func canContinueLater(_ response: URLResponse?) -> Bool {
        (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes"
    }

    func continueHeld(_ id: String) async -> Bool {
        await saving.removeValue(forKey: id)?.value
        if tasks[id] == nil {
            await findEarlier()
        }
        guard let task = tasks[id] else { return false }
        task.resume()
        return true
    }

    func cancel(_ id: String) {
        tasks.removeValue(forKey: id)?.cancel()
    }

    func forget(_ id: String) {
        tasks[id] = nil
    }

    func findEarlier() async {
        for (place, session) in sessions.enumerated() {
            await findEarlier(in: session, place: place)
        }
    }

    private func findEarlier(in session: URLSession, place: Int) async {
        for task in await session.allTasks {
            guard let task = task as? URLSessionDownloadTask, let id = task.taskDescription, tasks[id] == nil,
                  task.state == .running || task.state == .suspended else { continue }
            tasks[id] = task
            places[id] = place
        }
    }

    func finishBackgroundEvents(of session: String) async {
        guard delivered.remove(session) == nil else { return }
        await withCheckedContinuation { waiter in
            backgroundWaiters[session, default: []].append(waiter)
            _ = sessions
        }
    }

    func allDelivered(by session: String) {
        guard let waiters = backgroundWaiters.removeValue(forKey: session) else {
            delivered.insert(session)
            return
        }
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
        events.yield(.allDelivered(session: session.configuration.identifier ?? ""))
    }
}
#endif
