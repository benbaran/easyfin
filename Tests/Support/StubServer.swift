@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers requests in place of a real server, for the tests of CinewispCore and of the apps.
/// Each one is separate, so tests can run side by side.
final class StubServer: @unchecked Sendable {
    struct Reply {
        var status = 200
        var json = "{}"
        /// Sent instead of the text, for pictures.
        var data: Data?
        /// Nothing answers at all.
        var failure: URLError?
        /// The connection stays open without an answer.
        var isSilent = false
        /// The answer comes when this opens.
        var gate: Gate?

        func held(by gate: Gate?) -> Reply {
            var reply = self
            reply.gate = gate
            return reply
        }
    }

    typealias Answer = @Sendable (URLRequest) throws -> Reply

    private static let identifierHeader = "X-Stub-Server"
    nonisolated(unsafe) private static var servers: [String: StubServer] = [:]
    private static let lock = NSLock()

    private let identifier = UUID().uuidString
    private var answer: Answer
    private var recordedPaths: [String] = []

    /// What it answers can change during a test. An error means that no answer arrives.
    var reply: Answer {
        get { Self.lock.withLock { answer } }
        set { Self.lock.withLock { answer = newValue } }
    }

    init(reply: @escaping Answer = { _ in Reply() }) {
        answer = reply
        Self.lock.withLock { Self.servers[identifier] = self }
    }

    var requestedPaths: [String] { Self.lock.withLock { recordedPaths } }

    var urlSession: URLSession { URLSession(configuration: configuration) }

    var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        configuration.httpAdditionalHeaders = [Self.identifierHeader: identifier]
        return configuration
    }

    func client(for session: JellyfinSession, savedAnswers: SavedAnswers? = nil) -> JellyfinClient {
        JellyfinClient(session: session, urlSession: urlSession, savedAnswers: savedAnswers)
    }

    fileprivate static func reply(to request: URLRequest) -> Reply? {
        guard let identifier = request.value(forHTTPHeaderField: identifierHeader) else { return nil }
        let server = lock.withLock {
            servers[identifier]?.recordedPaths.append(request.url?.path ?? "")
            return servers[identifier]
        }
        do {
            return try server?.reply(request)
        } catch {
            return Reply(failure: error as? URLError ?? URLError(.badServerResponse))
        }
    }

    /// An address that takes every connection and never answers, so a video there neither starts nor fails.
    static let silentAddress: String = {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, length)
                listen(listener, SOMAXCONN)
                getsockname(listener, $0, &length)
            }
        }
        return "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))"
    }()

    static func session(user: String, address: String = "https://library.test") -> JellyfinSession {
        guard let url = URL(string: address) else {
            fatalError("The test address must be valid.")
        }
        return JellyfinSession(serverURL: url, accessToken: "token-\(user)", userID: user, username: user)
    }

    static func items(_ names: [String], type: String = "Movie", total: Int? = nil) -> String {
        let items = names.map { #"{"Id":"\#($0)","Name":"\#($0)","Type":"\#(type)"}"# }
        return #"{"Items":[\#(items.joined(separator: ","))],"TotalRecordCount":\#(total ?? names.count)}"#
    }
}

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let reply = StubServer.reply(to: request)
        guard reply?.isSilent != true else { return }
        if let gate = reply?.gate {
            gate.pass { [weak self] in self?.send(reply) }
        } else {
            send(reply)
        }
    }

    private func send(_ reply: StubServer.Reply?) {
        guard !hasStopped else { return }
        guard let reply, reply.failure == nil,
              let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: reply?.failure ?? URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data ?? Data(reply.json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Only used where requests load.
    private var hasStopped = false

    override func stopLoading() { hasStopped = true }
}

/// Holds answers back until the test has done something else first. Other tests' answers don't wait.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [() -> Void] = []

    /// Whether a request is waiting.
    var isReached: Bool { lock.withLock { !waiting.isEmpty } }

    func open() {
        let actions = lock.withLock {
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        actions.forEach { $0() }
    }

    /// Runs the action where it was asked for, now or when the gate opens.
    fileprivate func pass(_ action: @escaping () -> Void) {
        nonisolated(unsafe) let runLoop = CFRunLoopGetCurrent()
        let isOpen = lock.withLock {
            if !self.isOpen {
                waiting.append {
                    CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, action)
                    CFRunLoopWakeUp(runLoop)
                }
            }
            return self.isOpen
        }
        if isOpen { action() }
    }
}

extension URLRequest {
    /// Requests that reach a test server carry their contents as a stream.
    func bodyData() -> Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }

    var jsonBody: [String: Any]? {
        bodyData().flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}

extension URL {
    func query() -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.percentEncodedQuery
    }
}
