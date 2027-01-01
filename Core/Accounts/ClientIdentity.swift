import Foundation

/// How Cinewisp introduces itself to a Jellyfin server.
///
/// The device name appears when a family member approves a Quick Connect request and in the
/// server's device list, so it names the kind of device ("iPad", "Apple TV") in plain words.
public enum ClientIdentity {
    public static let applicationName = "Cinewisp"
    public static let deviceName = deviceName(forModelIdentifier: currentModelIdentifier())
    public static let applicationVersion = applicationVersion(from: Bundle.main.infoDictionary)

    /// The same for every request, because a library ties each sign-in to a device. It's a random name: asking a Mac for
    /// its own would search the local network, which macOS asks permission for.
    public static let deviceID = deviceID(savedIn: .standard)

    static func deviceID(savedIn defaults: UserDefaults) -> String {
        let key = "easyfin.deviceIdentifier"
        if let identifier = defaults.string(forKey: key) { return identifier }
        let identifier = UUID().uuidString
        defaults.set(identifier, forKey: key)
        return identifier
    }

    static let fallbackVersion = "1.0"

    private static let knownDeviceFamilies: [(prefix: String, name: String)] = [
        ("iPhone", "iPhone"),
        ("iPad", "iPad"),
        ("iPod", "iPod touch"),
        ("AppleTV", "Apple TV")
    ]

    /// Maps a hardware model identifier such as `iPad13,4` or `AppleTV14,1` to a familiar name.
    static func deviceName(forModelIdentifier identifier: String?) -> String {
        if let identifier,
           let family = knownDeviceFamilies.first(where: { identifier.hasPrefix($0.prefix) }) {
            return family.name
        }
        return platformDeviceName
    }

    /// Reads the marketing version from a bundle's Info.plist values.
    static func applicationVersion(from infoDictionary: [String: Any]?) -> String {
        guard let version = infoDictionary?["CFBundleShortVersionString"] as? String,
              !version.trimmingCharacters(in: .whitespaces).isEmpty else {
            return fallbackVersion
        }
        return version
    }

    /// What the device calls its own settings.
    public static var settingsName: String {
        #if os(macOS)
        return "System Settings"
        #else
        return "Settings"
        #endif
    }

    static var platformDeviceName: String {
        #if os(tvOS)
        return "Apple TV"
        #elseif os(iOS)
        return "iPhone"
        #elseif os(macOS)
        return "Mac"
        #else
        return "Apple device"
        #endif
    }

    /// Simulators report the host Mac's architecture from `uname`, so prefer the simulated model.
    private static func currentModelIdentifier() -> String? {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var systemInfo = utsname()
        guard uname(&systemInfo) == 0 else {
            return nil
        }
        return withUnsafeBytes(of: &systemInfo.machine) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
    }
}
