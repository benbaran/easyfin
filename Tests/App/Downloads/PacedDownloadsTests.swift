@testable import Cinewisp
@testable import CinewispCore
import Foundation
import os
import Testing

/// Downloads converted videos over connections that carry everything at once, so only the app keeps the order.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PacedDownloadsTests {
    private let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))

    @Test
    func onlyAFewPiecesAreOnTheirWayAtOnce() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let load = Load()
        server.change(to: { [store] path in
            if Self.isPiece(path) { load.add(saved: store.receivedPieces(for: "one")) }
            return .delay(0.05)
        })
        let transfers = try await begin(server)
        #expect(await eventually { store.hasVideo(for: "one") })
        #expect(load.most <= PiecePacer.atOnce)
        #expect(Self.pieces(of: server).count == 9)
        transfers.forget("one")
    }

    @Test
    func aSleepingAppHasHandedOverEverything() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        server.change(to: { $0 == "/opening.mp4" || $0 == "/part0.m4s" ? .delay(0.3) : .none })
        let transfers = try await begin(server)
        #expect(await eventually { server.requestedPaths.contains("/part1.m4s") })
        await transfers.sleep()?.value
        // Nothing waits for the app anymore. Only the system's own downloads keep to the times.
        #expect(await eventually { store.hasVideo(for: "one") })
        #expect(Set(Self.pieces(of: server)).count == 9)
        transfers.forget("one")
    }

    @Test
    func aPauseStopsWhatWasHandedOver() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        // These stay on their way, so there's no room for the next one.
        let silent = (3...5).map { "/part\($0).m4s" }
        server.change(to: { silent.contains($0) ? .silence : .none })
        let transfers = try await begin(server)
        #expect(await eventually { Set(server.requestedPaths).isSuperset(of: silent) })
        transfers.pause("one")
        await transfers.finishPausing("one")
        #expect(!transfers.isMoving("one"))
        #expect(await stays(for: .milliseconds(500)) { !server.requestedPaths.contains("/part6.m4s") })

        // It goes on without asking for anything that's here.
        server.change(to: { _ in .none })
        try begin(server, with: transfers)
        #expect(await eventually { store.hasVideo(for: "one") })
        #expect(server.requestedPaths.count { $0 == "/opening.mp4" } == 1)
        transfers.forget("one")
    }

    // MARK: Helpers

    private func begin(_ server: VideoServer) async throws -> SystemTransfers {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 100
        let transfers = SystemTransfers(store: store, configuration: configuration)
        try begin(server, with: transfers)
        return transfers
    }

    private func begin(_ server: VideoServer, with transfers: SystemTransfers) throws {
        let parts = (0..<8).map { "#EXTINF:1,\n/part\($0).m4s" }.joined(separator: "\n")
        let address = try #require(URL(string: server.address("/main.m3u8")))
        var pieces = try #require(DownloadPieces(
            list: "#EXTM3U\n#EXT-X-MAP:URI=\"/opening.mp4\"\n\(parts)\n#EXT-X-ENDLIST", at: address, recipe: "film"
        ))
        pieces.needsPace = true
        try transfers.begin(pieces, like: URLRequest(url: address), for: "one")
    }

    private static func server() async throws -> VideoServer {
        try await VideoServer(video: try await TestVideo.shared.value) { _ in .delay(0.1) }
    }

    private nonisolated static func isPiece(_ path: String) -> Bool {
        path.hasSuffix(".m4s") || path == "/opening.mp4"
    }

    private static func pieces(of server: VideoServer) -> [String] { server.requestedPaths.filter(isPiece) }
}

/// How many pieces were asked for and not here yet. It needs no clock, which a slow machine would put off.
private final class Load: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (asked: 0, most: 0))

    var most: Int { state.withLock { $0.most } }

    func add(saved: Int) {
        state.withLock {
            $0.asked += 1
            $0.most = max($0.most, $0.asked - saved)
        }
    }
}
