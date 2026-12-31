@testable import CinewispCore
import Foundation
import Testing

struct DeviceApprovalTests {
    @Test
    func scannedPicturesCarryTheCode() throws {
        let link = try #require(DeviceApproval.link(code: "123456"))
        #expect(link.absoluteString == "easyfin://approve?code=123456")
        #expect(DeviceApproval.code(from: link) == "123456")
        for other in ["easyfin://approve?code=12", "easyfin://approve", "easyfin://play/1?code=123456", "https://approve?code=123456"] {
            #expect(DeviceApproval.code(from: try #require(URL(string: other))) == nil)
        }
    }

    @Test
    func typedCodesKeepOnlyTheirDigits() {
        #expect(DeviceApproval.digits(in: "12 34-56") == "123456")
        #expect(DeviceApproval.digits(in: "1234567") == "123456")
        #expect(DeviceApproval.digits(in: "abc").isEmpty)
    }
}
