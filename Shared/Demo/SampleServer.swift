#if DEBUG
import CinewispCore
import Foundation

/// Answers the app's requests in place of a media server, for Demo Mode and UI tests. Everything between the screens
/// and the network works as it does with a real one.
final class SampleServer: URLProtocol, @unchecked Sendable {
    /// What a request asks for, without the parts that never change.
    struct Request {
        let method: String
        let path: [String]
        let query: [String: String]
        let body: [String: Any]

        func list(_ name: String) -> [String] {
            query[name]?.split(separator: ",").map(String.init) ?? []
        }

        func number(_ name: String) -> Int? { query[name].flatMap { Int($0) } }
    }

    struct Answer {
        var status = 200
        var data = Data()

        static let done = Answer(status: 204)
        static let missing = Answer(status: 404)
        static let refused = Answer(status: 401)

        static func json(_ object: Any) -> Answer {
            Answer(data: (try? JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed)) ?? Data())
        }

        static func encoded(_ value: some Encodable) -> Answer {
            Answer(data: (try? JSONEncoder().encode(value)) ?? Data())
        }
    }

    /// The library behind every request. It's set once, before the first one.
    @MainActor static var library: SampleLibrary?

    static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SampleServer.self]
        return URLSession(configuration: configuration)
    }()

    private var work: Task<Void, Never>?

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let details = Request(
            method: request.httpMethod ?? "GET",
            path: url.path.split(separator: "/").map(String.init),
            query: Self.query(of: url),
            body: Self.body(of: request)
        )
        work = Task { @MainActor in
            do {
                // Like most libraries at home, this one has no encryption at its usual port.
                guard let library = Self.library, url.scheme != "https" || url.port != 8_096 else {
                    throw URLError(.cannotConnectToHost)
                }
                let answer = try await library.answer(details)
                try Task.checkCancellation()
                finish(answer, for: url)
            } catch {
                guard !Task.isCancelled else { return }
                client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            }
        }
    }

    override func stopLoading() {
        work?.cancel()
    }

    private func finish(_ answer: Answer, for url: URL) {
        guard let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func query(of url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
    }

    /// By the time a request arrives here, its contents are a stream.
    private static func body(of request: URLRequest) -> [String: Any] {
        guard let stream = request.httpBodyStream else { return [:] }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer.prefix(count))
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
#endif
