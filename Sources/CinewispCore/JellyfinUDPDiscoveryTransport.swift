import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct JellyfinUDPDiscoveryTransport: ServerDiscoveryTransport {
    public init() {}

    public func responses(timeout: TimeInterval) async throws -> [ServerDiscoveryReply] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do {
                    continuation.resume(returning: try scan(timeout: timeout))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func scan(timeout: TimeInterval) throws -> [ServerDiscoveryReply] {
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else {
            throw JellyfinClientError.transport("Unable to open local network discovery.")
        }
        defer { close(descriptor) }

        var broadcast = 1
        guard setsockopt(
            descriptor,
            SOL_SOCKET,
            SO_BROADCAST,
            &broadcast,
            socklen_t(MemoryLayout<Int>.size)
        ) == 0 else {
            throw JellyfinClientError.transport(
                "\(ClientIdentity.applicationName) couldn't use automatic broadcast discovery. It will keep looking for Jellyfin on the local network."
            )
        }

        let flags = fcntl(descriptor, F_GETFL, 0)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) >= 0 else {
            throw JellyfinClientError.transport("Unable to configure local network discovery.")
        }

        var localAddress = sockaddr_in()
        localAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        localAddress.sin_family = sa_family_t(AF_INET)
        localAddress.sin_port = 0
        localAddress.sin_addr = in_addr(s_addr: 0)
        let bound = withUnsafePointer(to: &localAddress) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            throw JellyfinClientError.transport("Unable to access the local network.")
        }

        let message = Data("who is JellyfinServer?".utf8)
        let destinations = Self.broadcastAddresses()

        for _ in 0..<3 {
            for destination in destinations {
                Self.send(message, to: destination, descriptor: descriptor)
            }
            usleep(500_000)
        }

        let deadline = Date().addingTimeInterval(timeout)
        var responses: [ServerDiscoveryReply] = []
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while Date() < deadline {
            var sender = sockaddr_in()
            var senderLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &sender) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(descriptor, &buffer, buffer.count, 0, $0, &senderLength)
                }
            }
            if count > 0 {
                responses.append(ServerDiscoveryReply(
                    data: Data(buffer.prefix(count)),
                    sender: Self.text(of: sender.sin_addr)
                ))
            } else if errno != EAGAIN, errno != EWOULDBLOCK {
                throw JellyfinClientError.transport("Local server discovery was interrupted.")
            } else {
                usleep(100_000)
            }
        }
        return responses
    }

    private static func text(of address: in_addr) -> String? {
        var address = address
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address, &text, socklen_t(text.count)) != nil else { return nil }
        return String(cString: text)
    }

    private static func broadcastAddresses() -> [in_addr] {
        var addresses = [in_addr(s_addr: INADDR_BROADCAST)]
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else {
            return addresses
        }
        defer { freeifaddrs(interfaces) }

        var interface = firstInterface
        while true {
            let data = interface.pointee
            if let addressPointer = data.ifa_addr,
               let netmaskPointer = data.ifa_netmask,
               Int32(data.ifa_flags) & IFF_UP != 0,
               Int32(data.ifa_flags) & IFF_BROADCAST != 0,
               Int32(addressPointer.pointee.sa_family) == AF_INET {
                let address = UnsafeRawPointer(addressPointer)
                    .assumingMemoryBound(to: sockaddr_in.self)
                    .pointee
                let netmask = UnsafeRawPointer(netmaskPointer)
                    .assumingMemoryBound(to: sockaddr_in.self)
                    .pointee
                let hostAddress = address.sin_addr.s_addr
                let networkMask = netmask.sin_addr.s_addr
                let broadcastAddress = hostAddress | ~networkMask
                if hostAddress != in_addr(s_addr: INADDR_LOOPBACK).s_addr,
                   !addresses.contains(where: { $0.s_addr == broadcastAddress }) {
                    addresses.append(in_addr(s_addr: broadcastAddress))
                }
            }
            guard let next = data.ifa_next else { break }
            interface = next
        }
        return addresses
    }

    private static func send(_ data: Data, to address: in_addr, descriptor: Int32) {
        var serverAddress = sockaddr_in()
        serverAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        serverAddress.sin_family = sa_family_t(AF_INET)
        serverAddress.sin_port = UInt16(7359).bigEndian
        serverAddress.sin_addr = address
        data.withUnsafeBytes { bytes in
            withUnsafePointer(to: &serverAddress) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    _ = sendto(
                        descriptor,
                        bytes.baseAddress,
                        bytes.count,
                        0,
                        $0,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
    }
}
