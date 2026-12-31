import Foundation

public enum JellyfinURL {
    public static func normalizedServerURL(from value: String) -> URL? {
        var input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !input.contains("://") {
            let hasIPv6Address = input.filter { $0 == ":" }.count > 1
            if hasIPv6Address, !input.hasPrefix("[") {
                input = "http://[\(input)]"
            } else {
                input = "http://\(input)"
            }
        }
        guard var components = URLComponents(string: input),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        components.path = components.path.replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Whether an address only leads somewhere inside one network, such as the Wi-Fi at home.
    public static func isHomeOnly(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host.contains(":") {
            return host == "::1" || ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains { host.hasPrefix($0) }
        }
        let parts = host.split(separator: ".")
        let numbers = parts.compactMap { UInt8($0) }
        if parts.count == 4, numbers.count == 4 {
            switch (numbers[0], numbers[1]) {
            case (10, _), (127, _), (169, 254), (172, 16...31), (192, 168), (100, 64...127): return true
            default: return false
            }
        }
        return parts.count == 1 || ["local", "lan", "home", "internal", "arpa"].contains(parts.last)
    }

    /// Names such as "nas.lan" stay in the home, but the system doesn't know that and wants encryption for them too.
    private static func canBeUnencrypted(_ url: URL) -> Bool {
        let ending = url.host?.lowercased().split(separator: ".").last ?? ""
        return isHomeOnly(url) && !["lan", "home", "internal", "arpa"].contains(ending)
    }

    /// What someone may mean by the address they typed, most likely first.
    ///
    /// Encrypted addresses come first even if someone typed "http" wherever the system refuses all others.
    public static func serverCandidates(from value: String) -> [URL] {
        guard let typed = normalizedServerURL(from: value) else { return [] }
        guard typed.scheme == "http", !canBeUnencrypted(typed) else { return withUsualPort(typed) }
        var encrypted = URLComponents(url: typed, resolvingAgainstBaseURL: false)
        encrypted?.scheme = "https"
        return (encrypted?.url).map(withUsualPort).map { $0 + [typed] } ?? [typed]
    }

    private static func withUsualPort(_ address: URL) -> [URL] {
        guard address.port == nil, address.path.isEmpty else { return [address] }
        let port = address.scheme == "https" ? 8920 : 8096
        return [address, URL(string: "\(address.absoluteString):\(port)")].compactMap { $0 }
    }
}
