#if DEBUG && !os(tvOS)
import CinewispCore
import Foundation

/// Lets downloads seem to arrive in Demo Mode, one after the other. The files take no space, because they're empty inside.
@MainActor
final class SampleTransfers: DownloadTransfers {
    private static let size: Int64 = 900_000_000
    /// A test that pauses a download needs time to do so, even on a slow computer.
    private static let step: Int64 = SampleLibrary.isTesting("slow-downloads") ? 5_000_000 : 50_000_000

    let events: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let store: DownloadStore
    private var waiting: [String] = []
    private var received: [String: Int64] = [:]
    private var work: Task<Void, Never>?

    init(store: DownloadStore) {
        self.store = store
        (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
    }

    func isMoving(_ id: String) -> Bool { waiting.contains(id) }

    func begin(_ request: URLRequest, for id: String) {
        received[id] = 0
        move(id)
    }

    func begin(resuming data: Data, for id: String) { move(id) }

    func begin(_ pieces: DownloadPieces, like request: URLRequest, for id: String) throws { begin(request, for: id) }

    func pause(_ id: String) {
        guard isMoving(id) else { return }
        waiting.removeAll { $0 == id }
        // Any contents will do. They only say that this can continue.
        store.write(Data(id.utf8), to: store.resumeURL(for: id))
    }

    func finishPausing(_ id: String) async {}

    func cancel(_ id: String) { forget(id) }

    func forget(_ id: String) {
        waiting.removeAll { $0 == id }
        received[id] = nil
    }

    func findEarlier() async {}
    func finishBackgroundEvents() async {}
    func allDelivered() {}

    private func move(_ id: String) {
        waiting.append(id)
        guard work == nil else { return }
        work = Task {
            while let id = waiting.first {
                try? await Task.sleep(for: .milliseconds(500))
                guard waiting.first == id else { continue }
                let bytes = min(received[id, default: 0] + Self.step, Self.size)
                received[id] = bytes
                continuation.yield(.progress(id: id, received: bytes, expected: Self.size))
                if bytes == Self.size {
                    waiting.removeFirst()
                    finish(id)
                }
            }
            work = nil
        }
    }

    private func finish(_ id: String) {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        do {
            try Data().write(to: file)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(Self.size))
            try handle.close()
            try store.keep(file, for: id)
            continuation.yield(.finished(id: id))
        } catch {
            Diagnostics.record("Keeping a sample download", in: .storage, error: error)
            continuation.yield(.failed(id: id, resumeData: nil))
        }
    }
}
#endif
