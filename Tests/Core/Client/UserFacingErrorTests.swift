@testable import CinewispCore
import Foundation
import Testing

@Suite
struct UserFacingErrorTests {
    @Test
    func mapsAuthenticationAndNetworkFailuresWithoutTechnicalText() {
        let signIn = UserFacingError.presentation(for: JellyfinClientError.unauthorized)
        #expect(signIn.title == "We couldn't sign you in")
        #expect(signIn.message.contains("sign in with a code"))
        let noCodes = UserFacingError.presentation(for: JellyfinClientError.quickConnectDisabled)
        #expect(!(noCodes.title + noCodes.message).contains("Quick Connect"))

        let network = UserFacingError.presentation(
            for: JellyfinClientError.transport("NSURLErrorDomain -1001 timeout")
        )
        #expect(network.title == "Library unavailable")
        #expect(!network.message.contains("NSURLError"))
        #expect(!network.message.contains("1001"))
    }

    @Test
    func explainsIncompleteLibrarySetupWithRecoverySteps() {
        let presentation = UserFacingError.presentation(for: JellyfinClientError.startupWizardIncomplete)

        #expect(presentation.title == "This library isn't ready yet")
        #expect(presentation.message.contains("finish its initial setup"))
        #expect(presentation.message.contains("then try again"))
    }

    @Test
    func mapsUnexpectedFailuresGenerically() {
        struct ExampleFailure: Error {}

        let presentation = UserFacingError.presentation(for: ExampleFailure())
        #expect(presentation.title == "Something went wrong")
        #expect(presentation.message == "Cinewisp couldn't finish that request. Try again in a moment.")
    }

    @Test
    func recognizesStoppedRequestsAsCancellation() {
        #expect(UserFacingError.isCancellation(CancellationError()))
        #expect(UserFacingError.isCancellation(URLError(.cancelled)))
        #expect(!UserFacingError.isCancellation(URLError(.notConnectedToInternet)))
        #expect(!UserFacingError.isCancellation(JellyfinClientError.transport("cancelled")))

        let presentation = UserFacingError.presentation(for: URLError(.cancelled))
        #expect(presentation.title == "Request stopped")
    }
}
