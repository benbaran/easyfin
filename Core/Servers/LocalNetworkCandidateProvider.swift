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

        var ownAddresses: [UInt32] = []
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
                ownAddresses.append(address.bigEndian)
            }
            guard let next = data.ifa_next else { break }
            interface = next
        }

        return serverURLs(near: ownAddresses)
#endif
    }

    /// Everywhere a library could be in the same home as these addresses of this device.
    static func serverURLs(near ownAddresses: [UInt32]) -> [URL] {
        ownAddresses
            // This device itself.
            .filter { $0 >> 24 != 127 }
            .map { $0 & 0xFFFF_FF00 }
            .uniqued()
            .flatMap { prefix in
                (1...254).compactMap { host in
                    let address = prefix | UInt32(host)
                    let octets = [24, 16, 8, 0].map { String((address >> $0) & 0xFF) }
                    return URL(string: "http://\(octets.joined(separator: ".")):8096")
                }
            }
    }
}

extension Array where Element: Hashable {
    /// Keeps the first of each, in the same order.
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
