import Network

/// Knows whether the current connection has a data allowance worth protecting.
final class NetworkConditions: Sendable {
    static let shared = NetworkConditions()

    private let monitor = NWPathMonitor()
    /// Speaks up when the device joins, leaves, or changes networks.
    let changes: AsyncStream<Void>

    private init() {
        let (changes, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.changes = changes
        monitor.pathUpdateHandler = { _ in continuation.yield() }
        monitor.start(queue: DispatchQueue(label: "io.github.benbaran.easyfin.network-conditions"))
    }

    /// Whether the device has no connection at all.
    var isOffline: Bool { monitor.currentPath.status == .unsatisfied }

    var isDataLimited: Bool {
        monitor.currentPath.isExpensive || monitor.currentPath.isConstrained
    }
}
