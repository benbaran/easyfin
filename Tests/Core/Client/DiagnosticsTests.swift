@testable import CinewispCore
import Foundation
import Testing

struct DiagnosticsTests {
    @Test
    func requestsAreDescribedWithoutPrivateDetails() throws {
        let url = try #require(URL(
            string: "https://media.smith.example/SmithFamily/Items/4f2a/Images/Primary?api_key=secret&searchTerm=private"
        ))
        var request = URLRequest(url: url)
        #expect(Diagnostics.endpoint(of: request) == "GET Items/*/Images/*")
        request.httpMethod = "POST"
        request.url = URL(string: "http://10.0.0.5:8096/Sessions/Playing/Stopped")
        #expect(Diagnostics.endpoint(of: request) == "POST Sessions/Playing/Stopped")
    }

    @Test
    func errorsAreDescribedByKindOnly() throws {
        let unreachable = URLError(.cannotFindHost, userInfo: [
            NSURLErrorFailingURLStringErrorKey: "https://media.smith.example",
            NSLocalizedDescriptionKey: "media.smith.example could not be found"
        ])
        #expect(Diagnostics.summary(of: unreachable) == "NSURLErrorDomain -1003")
        #expect(Diagnostics.summary(of: JellyfinClientError.transport("media.smith.example")) == "connection")
        #expect(Diagnostics.summary(of: JellyfinClientError.requestFailed(503)) == "HTTP 503")
        #expect(Diagnostics.summary(of: JellyfinClientError.unauthorized) == "unauthorized")
        #expect(Diagnostics.summary(of: nil) == "unknown")
        let badReply = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([String: Int].self, from: Data(#"{"smith": "private"}"#.utf8))
        }
        #expect(Diagnostics.summary(of: badReply) == "decoding, type mismatch")
    }

    @Test
    func optionalWorkReturnsItsResultOrNothing() {
        #expect(Diagnostics.attempt("Reading", in: .storage) { 3 } == 3)
        let failed: Int? = Diagnostics.attempt("Reading", in: .storage) { throw CocoaError(.fileNoSuchFile) }
        #expect(failed == nil)
    }
}
