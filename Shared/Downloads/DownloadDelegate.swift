#if !os(tvOS)
import CinewispCore
import Foundation

/// What a piece is called while the system moves it, which is all that's left after the app was closed.
struct PieceName: Sendable {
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

struct PieceArrival: Sendable {
    let piece: PieceName
    let date: Date
}

/// Hears from the system on its own thread. A finished file must be moved before the system deletes it.
final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let store: DownloadStore
    private let events: AsyncStream<DownloadEvent>.Continuation
    private let arrivals: AsyncStream<PieceArrival>.Continuation
    private let lock = NSLock()
    private var lastReports: [String: Date] = [:]
    /// When one piece fails, so do the others. Once is enough to hear.
    private var endedAttempts: Set<String> = []

    init(
        store: DownloadStore,
        events: AsyncStream<DownloadEvent>.Continuation,
        arrivals: AsyncStream<PieceArrival>.Continuation
    ) {
        self.store = store
        self.events = events
        self.arrivals = arrivals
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
        arrivals.yield(PieceArrival(piece: piece, date: .now))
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
