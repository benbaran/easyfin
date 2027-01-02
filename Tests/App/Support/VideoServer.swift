import Foundation
import Network

/// Sends a real video over a real connection, with whatever trouble a test asks for.
final class VideoServer: @unchecked Sendable {
    enum Trouble: Sendable {
        case none
        case status(Int)
        /// Accepts the request and never answers.
        case silence
        case delay(Double)
        case bytesPerSecond(Int)
        /// Hangs up after this share of the answer.
        case cutOff(Double)
        case nonsense
        /// What Jellyfin sends for the missing rest of an incomplete file.
        case empty
    }

    static let filePath = "/file.mp4"
    static let playlistPath = "/main.m3u8"

    private let queue = DispatchQueue(label: "video-server")
    private let video: TestVideo
    private let pages: [String: Data]
    private let lock = NSLock()
    private var currentTrouble: @Sendable (String) -> Trouble
    private var paths: [String] = []
    private var starts: [Int] = []
    private var connections: [NWConnection] = []
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    /// - Parameter pages: What else it has, by its path.
    init(
        video: TestVideo,
        pages: [String: Data] = [:],
        trouble: @escaping @Sendable (String) -> Trouble = { _ in .none }
    ) async throws {
        self.video = video
        self.pages = pages
        currentTrouble = trouble
        try await start()
    }

    var requestedPaths: [String] { lock.withLock { paths } }
    /// Where in a file each request for only a part of it began.
    var requestedStarts: [Int] { lock.withLock { starts } }

    func change(to trouble: @escaping @Sendable (String) -> Trouble) {
        lock.withLock { currentTrouble = trouble }
    }

    func address(_ path: String) -> String { "http://127.0.0.1:\(port)\(path)" }

    func stop() {
        lock.withLock {
            listener?.cancel()
            listener = nil
            connections.forEach { $0.forceCancel() }
            connections = []
        }
    }

    /// Answers at the same address as before.
    func start() async throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port) ?? .any)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        lock.withLock { self.listener = listener }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { state in
                if state == .ready {
                    listener.stateUpdateHandler = nil
                    continuation.resume()
                }
            }
            listener.start(queue: queue)
        }
        port = listener.port?.rawValue ?? 0
    }

    private func accept(_ connection: NWConnection) {
        lock.withLock { connections.append(connection) }
        connection.start(queue: queue)
        receive(from: connection, received: Data())
    }

    private func receive(from connection: NWConnection, received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, error == nil else { return }
            let all = received + data
            guard all.range(of: Data("\r\n\r\n".utf8)) != nil else {
                if !isComplete { self.receive(from: connection, received: all) }
                return
            }
            self.answer(String(bytes: all, encoding: .utf8) ?? "", on: connection)
        }
    }

    private func answer(_ request: String, on connection: NWConnection) {
        let lines = request.components(separatedBy: "\r\n")
        let target = lines[0].split(separator: " ").dropFirst().first ?? ""
        let path = String(target.prefix { $0 != "?" })
        let trouble = lock.withLock {
            paths.append(path)
            return currentTrouble(path)
        }
        guard var content = content(at: path) else {
            send(status: 404, headers: [], body: Data(), on: connection)
            return
        }
        var status = 200
        // With a tag, the system knows that the rest of a file still belongs to the beginning it has.
        var headers = ["Accept-Ranges: bytes", "ETag: \"\(content.count)\"", "Content-Type: \(Self.contentType(of: path))"]
        switch trouble {
        case .silence: return
        case .status(let code):
            send(status: code, headers: [], body: Data(), on: connection)
            return
        default: content = Self.spoil(content, with: trouble)
        }
        if let range = lines.first(where: { $0.lowercased().hasPrefix("range: bytes=") }) {
            let bounds = range.dropFirst("range: bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
            let start = min(Int(bounds[0]) ?? 0, content.count - 1)
            let end = min(bounds.count > 1 ? Int(bounds[1]) ?? content.count - 1 : content.count - 1, content.count - 1)
            headers.append("Content-Range: bytes \(start)-\(end)/\(content.count)")
            lock.withLock { starts.append(start) }
            content = content.subdata(in: start..<end + 1)
            status = 206
        }
        switch trouble {
        case .delay(let seconds):
            queue.asyncAfter(deadline: .now() + seconds) { [content, headers, status] in
                self.send(status: status, headers: headers, body: content, on: connection)
            }
        case .bytesPerSecond(let speed):
            sendHead(status: status, headers: headers, length: content.count, on: connection)
            trickle(content, speed: speed, on: connection)
        case .cutOff(let share):
            sendHead(status: status, headers: headers, length: content.count, on: connection)
            connection.send(content: content.prefix(Int(Double(content.count) * share)), completion: .contentProcessed { _ in
                connection.cancel()
            })
        default:
            send(status: status, headers: headers, body: content, on: connection)
        }
    }

    /// What the app gets when it asks by itself, without a player.
    func answer(at path: String) -> Data? {
        content(at: path).map { Self.spoil($0, with: lock.withLock { currentTrouble(path) }) }
    }

    private static func spoil(_ content: Data, with trouble: Trouble) -> Data {
        switch trouble {
        case .nonsense: Data(repeating: 0x5A, count: content.count)
        case .empty: Data(count: 24)
        default: content
        }
    }

    private static func contentType(of path: String) -> String {
        if path.hasSuffix("m3u8") { return "application/vnd.apple.mpegurl" }
        return path.hasSuffix("vtt") ? "text/vtt" : "video/mp4"
    }

    private func content(at path: String) -> Data? {
        if let page = pages[path] { return page }
        if path == Self.filePath { return video.file }
        if path == "/opening.mp4" { return video.opening }
        if path == Self.playlistPath {
            let parts = video.parts.indices.map { "#EXTINF:\(TestVideo.partSeconds).0,\n/part\($0).m4s" }
            return Data("""
            #EXTM3U
            #EXT-X-VERSION:7
            #EXT-X-TARGETDURATION:\(TestVideo.partSeconds)
            #EXT-X-PLAYLIST-TYPE:VOD
            #EXT-X-MAP:URI="/opening.mp4"
            \(parts.joined(separator: "\n"))
            #EXT-X-ENDLIST

            """.utf8)
        }
        guard path.hasPrefix("/part"), let number = Int(path.dropFirst(5).prefix { $0.isNumber }),
              video.parts.indices.contains(number) else { return nil }
        return video.parts[number]
    }

    private func sendHead(status: Int, headers: [String], length: Int, on connection: NWConnection) {
        let head = ["HTTP/1.1 \(status) Test", "Content-Length: \(length)", "Connection: close"] + headers
        connection.send(content: Data((head.joined(separator: "\r\n") + "\r\n\r\n").utf8), completion: .idempotent)
    }

    private func send(status: Int, headers: [String], body: Data, on connection: NWConnection) {
        sendHead(status: status, headers: headers, length: body.count, on: connection)
        connection.send(content: body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func trickle(_ content: Data, speed: Int, on connection: NWConnection) {
        guard !content.isEmpty else {
            connection.cancel()
            return
        }
        let piece = max(speed / 10, 1)
        connection.send(content: content.prefix(piece), completion: .contentProcessed { [weak self] error in
            guard let self, error == nil else { return }
            self.queue.asyncAfter(deadline: .now() + 0.1) {
                self.trickle(Data(content.dropFirst(piece)), speed: speed, on: connection)
            }
        })
    }
}
