import Network

/// Knows whether the current connection has a data allowance worth protecting.
final class NetworkConditions: Sendable {
    static let shared = NetworkConditions()

    private let monitor = NWPathMonitor()

    private init() {
        monitor.start(queue: DispatchQueue(label: "io.github.benbaran.easyfin.network-conditions"))
    }

    var isDataLimited: Bool {
        monitor.currentPath.isExpensive || monitor.currentPath.isConstrained
    }
}
