@testable import EasyFinCore
import Foundation
import Testing

@Suite
struct UserFacingErrorTests {
    @Test
    func mapsAuthenticationAndNetworkFailuresWithoutTechnicalText() {
        let signIn = UserFacingError.presentation(for: JellyfinClientError.unauthorized)
        #expect(signIn.title == "We couldn't sign you in")
        #expect(signIn.message.contains("Quick Connect"))

        let network = UserFacingError.presentation(
            for: JellyfinClientError.transport("NSURLErrorDomain -1001 timeout")
        )
        #expect(network.title == "Library unavailable")
        #expect(!network.message.contains("NSURLError"))
        #expect(!network.message.contains("1001"))
    }

    @Test
    func mapsUnexpectedFailuresGenerically() {
        struct ExampleFailure: Error {}

        let presentation = UserFacingError.presentation(for: ExampleFailure())
        #expect(presentation.title == "Something went wrong")
        #expect(presentation.message == "EasyFin couldn't finish that request. Try again in a moment.")
    }
}
