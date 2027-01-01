@testable import CinewispCore
import Foundation
import Testing

@Suite
struct ClientIdentityTests {
    /// Asking a Mac for its own name would search the local network, and could change between requests.
    @Test
    func theDeviceKeepsARandomIdentifier() {
        let defaults = MemoryDefaults()
        let identifier = ClientIdentity.deviceID(savedIn: defaults)
        #expect(UUID(uuidString: identifier) != nil)
        #expect(ClientIdentity.deviceID(savedIn: defaults) == identifier)
        #expect(ClientIdentity.deviceID(savedIn: MemoryDefaults()) != identifier)
    }

    @Test
    func namesDevicesInPlainWords() {
        #expect(ClientIdentity.deviceName(forModelIdentifier: "iPhone16,2") == "iPhone")
        #expect(ClientIdentity.deviceName(forModelIdentifier: "iPad13,4") == "iPad")
        #expect(ClientIdentity.deviceName(forModelIdentifier: "iPod9,1") == "iPod touch")
        #expect(ClientIdentity.deviceName(forModelIdentifier: "AppleTV14,1") == "Apple TV")
    }

    @Test
    func fallsBackToThePlatformNameForUnknownHardware() {
        #expect(ClientIdentity.deviceName(forModelIdentifier: "arm64") == ClientIdentity.platformDeviceName)
        #expect(ClientIdentity.deviceName(forModelIdentifier: nil) == ClientIdentity.platformDeviceName)
        #expect(ClientIdentity.deviceName(forModelIdentifier: "") == ClientIdentity.platformDeviceName)
    }

    @Test
    func readsTheInstalledAppVersion() {
        #expect(ClientIdentity.applicationVersion(from: ["CFBundleShortVersionString": "2.3.1"]) == "2.3.1")
    }

    @Test
    func fallsBackWhenTheVersionIsMissing() {
        #expect(ClientIdentity.applicationVersion(from: nil) == ClientIdentity.fallbackVersion)
        #expect(ClientIdentity.applicationVersion(from: [:]) == ClientIdentity.fallbackVersion)
        #expect(ClientIdentity.applicationVersion(from: ["CFBundleShortVersionString": " "]) == ClientIdentity.fallbackVersion)
        #expect(ClientIdentity.applicationVersion(from: ["CFBundleShortVersionString": 2]) == ClientIdentity.fallbackVersion)
    }
}
