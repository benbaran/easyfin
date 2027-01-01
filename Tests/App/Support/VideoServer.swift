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
        /// Makes the file while sending it, so it can only send all of it from the beginning.
        case converting(bytesPerSecond: Int)
        /// Hangs up after this share of the answer.
        case cutOff(Double)
        case nonsense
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
        if case .converting(let speed) = trouble {
            sendHead(status: 200, headers: ["Content-Type: video/mp4", "Transfer-Encoding: chunked"], length: nil, on: connection)
            trickle(content, speed: speed, inChunks: true, on: connection)
            return
        }
        var status = 200
        var headers = ["Accept-Ranges: bytes", "ETag: \"\(content.count)\"", "Content-Type: \(Self.contentType(of: path))"]
        switch trouble {
        case .silence: return
        case .status(let code):
            send(status: code, headers: [], body: Data(), on: connection)
            return
        case .nonsense: content = Data(repeating: 0x5A, count: content.count)
        default: break
        }
        if let range = Self.range(in: lines, of: content.count) {
            headers.append("Content-Range: bytes \(range.lowerBound)-\(range.upperBound)/\(content.count)")
            lock.withLock { starts.append(range.lowerBound) }
            content = content.subdata(in: range.lowerBound..<range.upperBound + 1)
            status = 206
        }
        send(content, status: status, headers: headers, with: trouble, on: connection)
    }

    private func send(_ content: Data, status: Int, headers: [String], with trouble: Trouble, on connection: NWConnection) {
        switch trouble {
        case .delay(let seconds):
            queue.asyncAfter(deadline: .now() + seconds) {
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

    /// The part of a file that someone asks for.
    private static func range(in lines: [String], of count: Int) -> ClosedRange<Int>? {
        guard let line = lines.first(where: { $0.lowercased().hasPrefix("range: bytes=") }) else { return nil }
        let bounds = line.dropFirst("range: bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
        let start = min(Int(bounds[0]) ?? 0, count - 1)
        return start...min(bounds.count > 1 ? Int(bounds[1]) ?? count - 1 : count - 1, count - 1)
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

    private func sendHead(status: Int, headers: [String], length: Int?, on connection: NWConnection) {
        let lengths = length.map { ["Content-Length: \($0)"] } ?? []
        let head = ["HTTP/1.1 \(status) Test", "Connection: close"] + lengths + headers
        connection.send(content: Data((head.joined(separator: "\r\n") + "\r\n\r\n").utf8), completion: .idempotent)
    }

    private func send(status: Int, headers: [String], body: Data, on connection: NWConnection) {
        sendHead(status: status, headers: headers, length: body.count, on: connection)
        connection.send(content: body, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// - Parameter inChunks: Says how long each piece is, because nobody knows yet how long the whole file will be.
    private func trickle(_ content: Data, speed: Int, inChunks: Bool = false, on connection: NWConnection) {
        guard !content.isEmpty else {
            connection.send(content: inChunks ? Data("0\r\n\r\n".utf8) : nil, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        let piece = max(speed / 10, 1)
        var next = Data(content.prefix(piece))
        if inChunks {
            next = Data("\(String(next.count, radix: 16))\r\n".utf8) + next + Data("\r\n".utf8)
        }
        connection.send(content: next, completion: .contentProcessed { [weak self] error in
            guard let self, error == nil else { return }
            self.queue.asyncAfter(deadline: .now() + 0.1) {
                self.trickle(Data(content.dropFirst(piece)), speed: speed, inChunks: inChunks, on: connection)
            }
        })
    }
}
