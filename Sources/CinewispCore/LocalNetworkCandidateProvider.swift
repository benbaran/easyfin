import Foundation
#if canImport(Darwin)
import Darwin
#endif

public enum LocalNetworkCandidateProvider {
    public static func serverURLs() -> [URL] {
#if !canImport(Darwin)
        return []
#else
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else {
            return []
        }
        defer { freeifaddrs(interfaces) }

        var prefixes: Set<UInt32> = []
        var interface = firstInterface
        while true {
            let data = interface.pointee
            if let addressPointer = data.ifa_addr,
               Int32(data.ifa_flags) & IFF_UP != 0,
               // Mobile networks and VPNs don't lead to neighbors, only to strangers.
               Int32(data.ifa_flags) & IFF_BROADCAST != 0,
               Int32(addressPointer.pointee.sa_family) == AF_INET {
                let address = UnsafeRawPointer(addressPointer)
                    .assumingMemoryBound(to: sockaddr_in.self)
                    .pointee.sin_addr.s_addr
                let octets = address.bigEndian
                if octets >> 24 != 127 {
                    prefixes.insert(octets & 0xFFFF_FF00)
                }
            }
            guard let next = data.ifa_next else { break }
            interface = next
        }

        return prefixes
            .flatMap { prefix in
                (1...254).compactMap { host in
                    let address = prefix | UInt32(host)
                    let octets = [
                        (address >> 24) & 0xFF,
                        (address >> 16) & 0xFF,
                        (address >> 8) & 0xFF,
                        address & 0xFF
                    ]
                    let host = octets.map(String.init).joined(separator: ".")
                    return URL(string: "http://\(host):8096")
                }
            }
            .uniqued()
#endif
    }
}

extension Array where Element: Hashable {
    /// Keeps the first of each, in the same order.
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
