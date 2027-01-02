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
    /// Pieces that the app asks for little by little, and how to ask for them.
    private var pacer = PiecePacer()
    private var paced: [String: (pieces: DownloadPieces, request: URLRequest)] = [:]
    private var isAwake = true
    /// Paused downloads whose place is still being saved.
    private var pausing: [String: Task<Void, Never>] = [:]
    private var backgroundWaiters: [CheckedContinuation<Void, Never>] = []

    init(store: DownloadStore, configuration: URLSessionConfiguration = SystemTransfers.backgroundConfiguration) {
        self.store = store
        self.configuration = configuration
        let (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
        self.events = events
        self.continuation = continuation
        let (arrivals, arrivalContinuation) = AsyncStream<PieceArrival>.makeStream()
        delegate = DownloadDelegate(store: store, events: continuation, arrivals: arrivalContinuation)
        Task { [weak self] in
            for await arrival in arrivals {
                self?.arrived(arrival)
            }
        }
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
        if pieces.needsPace {
            paced[id] = (pieces, request)
            pacer.add(id, missing: missing, of: pieces)
            askForPacedPieces()
        } else {
            handOver(missing.map { (PieceName(id: id, attempt: attempt, index: $0), nil) }, of: pieces, like: request)
        }
    }

    /// A long film has more than a thousand, which takes the system a moment.
    private func handOver(_ names: [(piece: PieceName, date: Date?)], of pieces: DownloadPieces, like request: URLRequest) {
        queueing = Task.detached { [session, queueing] in
            await queueing?.value
            for (name, date) in names {
                guard await self.attempts[name.id] == name.attempt else { return }
                Self.begin(name, at: date, of: pieces, like: request, in: session)
            }
        }
    }

    private nonisolated static func begin(
        _ name: PieceName, at date: Date?, of pieces: DownloadPieces, like request: URLRequest, in session: URLSession
    ) {
        var request = request
        request.url = pieces.addresses[name.index]
        let task = session.downloadTask(with: request)
        task.taskDescription = name.text
        task.earliestBeginDate = date
        task.resume()
    }

    // MARK: At the library's pace

    private func askForPacedPieces() {
        guard isAwake else {
            sleep()
            return
        }
        handOver(pacer.next().map { ($0, nil) })
    }

    private func handOver(_ schedule: [(piece: PiecePacer.Piece, date: Date?)]) {
        for (id, part) in Dictionary(grouping: schedule, by: \.piece.id) {
            guard let attempt = attempts[id], let (pieces, request) = paced[id] else { continue }
            handOver(part.map { (PieceName(id: id, attempt: attempt, index: $0.piece.index), $0.date) }, of: pieces, like: request)
        }
    }

    private func arrived(_ arrival: PieceArrival) {
        let piece = arrival.piece
        guard paced[piece.id] != nil, attempts[piece.id] == piece.attempt else { return }
        pacer.arrived(.init(id: piece.id, index: piece.index), at: arrival.date)
        askForPacedPieces()
    }

    /// The app may sleep at any moment now, so the system gets everything that's left.
    /// - Returns: Once the system has it.
    @discardableResult
    func sleep() -> Task<Void, Never>? {
        isAwake = false
        handOver(pacer.schedule(from: .now).map { ($0.piece, $0.date) })
        return queueing
    }

#if os(macOS)
    /// The app is about to end, so nothing may happen later.
    func end() {
        for (piece, date) in pacer.schedule(from: .now) {
            guard let attempt = attempts[piece.id], let (pieces, request) = paced[piece.id] else { continue }
            Self.begin(PieceName(id: piece.id, attempt: attempt, index: piece.index), at: date, of: pieces, like: request, in: session)
        }
    }
#endif

    /// Asks as quickly as the library allows again, instead of waiting for the time of each piece.
    func wakeUp() async {
        guard !isAwake else { return }
        isAwake = true
        await queueing?.value
        guard !paced.isEmpty else { return }
        let waiting = await session.allTasks.compactMap { task -> (task: URLSessionTask, piece: PieceName)? in
            guard let piece = PieceName(task.taskDescription), paced[piece.id] != nil, attempts[piece.id] == piece.attempt,
                  let date = task.earliestBeginDate, date > .now, task.countOfBytesReceived == 0 else { return nil }
            return (task, piece)
        }
        // It may have gone to sleep again meanwhile.
        guard isAwake else { return }
        waiting.reversed().forEach { $0.task.cancel() }
        pacer.takeBack(waiting.map { .init(id: $0.piece.id, index: $0.piece.index) })
        askForPacedPieces()
    }

    // MARK: Stopping

    /// What arrived stays, and a later attempt goes on from there.
    private func stopPieces(_ id: String) -> Task<Void, Never>? {
        if paced.removeValue(forKey: id) != nil {
            pacer.remove(id)
            askForPacedPieces()
        }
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
#endif
