@testable import CinewispCore
import Testing

struct LocalNetworkCandidateTests {
    @Test
    func looksAtEveryAddressInTheSameHomeOnce() {
        // 192.168.1.23 by cable and .24 by Wi-Fi, and 10.0.0.5 in the guest network.
        let addresses = LocalNetworkCandidateProvider.serverURLs(near: [0xC0A8_0117, 0xC0A8_0118, 0x0A00_0005])
            .map(\.absoluteString)
        #expect(addresses.count == 508)
        #expect(Set(addresses).count == 508)
        #expect(addresses.first == "http://192.168.1.1:8096")
        #expect(addresses[253] == "http://192.168.1.254:8096")
        #expect(addresses.last == "http://10.0.0.254:8096")
    }

    @Test
    func neverLooksAtThisDeviceItself() {
        #expect(LocalNetworkCandidateProvider.serverURLs(near: [0x7F00_0001]).isEmpty)
        #expect(LocalNetworkCandidateProvider.serverURLs(near: []).isEmpty)
    }
}
