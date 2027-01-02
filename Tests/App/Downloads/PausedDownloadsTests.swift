@testable import Cinewisp
@testable import CinewispCore
import Foundation
import os
import Testing

/// Pauses real downloads over a real connection, because only the system knows whether they can go on.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PausedDownloadsTests {
    private let defaults = MemoryDefaults()
    private let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))
    /// Begins with empty bytes, so nothing takes it for a movie with a header.
    private let file = Data(count: 16) + Data((0..<4_000_000).map { UInt8(truncatingIfNeeded: $0 / 1_000) })

    @Test
    func aVideoGoesOnWhereItWasPausedEvenRightAway() async throws {
        let server = try await videoServer()
        defer { server.stop() }
        let downloads = try await downloadsPausedHalfway(server)

        // Its place may still be on its way to the disk.
        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 1 }, situation(downloads, server))
        let record = try #require(downloads.record(for: "one"))
        #expect(try Data(contentsOf: store.videoURL(for: record.id)) == file)
        #expect(server.requestedStarts.count == 1)
        #expect(server.requestedStarts.allSatisfy { $0 > 0 })
    }

    @Test
    func pausingAgainRightAfterResumingKeepsItPaused() async throws {
        let server = try await videoServer()
        defer { server.stop() }
        let downloads = try await downloadsPausedHalfway(server)

        let record = try #require(downloads.record(for: "one"))
        let resuming = Task { await downloads.resume(record) }
        #expect(await eventually { downloads.record(for: "one")?.state == .waiting })
        downloads.pause(record)
        await resuming.value
        #expect(await stays(for: .seconds(1)) { downloads.record(for: "one")?.state == .paused })

        await downloads.resume(record)
        #expect(await eventually { downloads.finished.count == 1 }, situation(downloads, server))
        #expect(server.requestedStarts.allSatisfy { $0 > 0 })
    }

    @Test
    func aVideoStartsOverByItselfWhenTheRestCannotBeSent() async throws {
        let server = try await videoServer()
        defer { server.stop() }
        let downloads = try await downloadsPausedHalfway(server)

        let hasRefused = OSAllocatedUnfairLock(initialState: false)
        server.change(to: { path in
            guard path == "/Videos/one/stream" else { return .none }
            return hasRefused.withLock { refused in
                defer { refused = true }
                return refused ? .none : .status(500)
            }
        })
        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 1 || downloads.record(for: "one")?.state == .failed })
        let record = try #require(downloads.record(for: "one"))
        #expect(record.state == .finished)
        #expect(try Data(contentsOf: store.videoURL(for: record.id)) == file)
        #expect(downloads.errorMessage == nil)
    }

    // MARK: Converted videos

    @Test
    func aConvertedVideoGoesOnWithThePieceThatWasOnItsWay() async throws {
        let video = try await TestVideo.shared.value
        let server = try await convertingServer(video)
        defer { server.stop() }
        server.change(to: { $0 == "/part4.m4s" ? .silence : .none })
        let downloads = try downloadsModel(server)
        await downloads.add([Self.film])
        // This piece stays on its way, so the pause comes at the same place on a busy computer too.
        #expect(await eventually { server.requestedPaths.contains("/part4.m4s") }, situation(downloads, server))
        let record = try #require(downloads.record(for: "one"))
        #expect(await eventually { store.receivedPieces(for: record.id) >= 3 })
        downloads.pause(record)
        #expect(await stays(for: .seconds(1)) { !server.requestedPaths.contains("/part5.m4s") }, "\(server.requestedPaths)")

        server.change(to: { _ in .none })
        await downloads.resume(record)
        #expect(await eventually { downloads.finished.count == 1 }, situation(downloads, server))
        // Nothing came twice, except what was still on its way.
        let twice = Dictionary(grouping: server.requestedPaths.filter { $0.hasSuffix(".m4s") || $0 == "/opening.mp4" }) { $0 }
            .filter { $1.count > 1 }
        #expect(twice.count <= 1)
        #expect(await DownloadsModel.length(of: store.videoURL(for: record.id)).map { Int($0.rounded()) } == video.seconds)
    }

    @Test
    func aConversionThatStopsGoesOnByItself() async throws {
        let server = try await convertingServer(try await TestVideo.shared.value)
        defer { server.stop() }
        let hasFailed = OSAllocatedUnfairLock(initialState: false)
        server.change(to: { path in
            guard path == "/part4.m4s" else { return .none }
            return hasFailed.withLock { failed in
                defer { failed = true }
                return failed ? .none : .status(500)
            }
        })
        let downloads = try downloadsModel(server)
        await downloads.add([Self.film])
        #expect(await eventually { downloads.finished.count == 1 || downloads.record(for: "one")?.state == .failed })
        #expect(downloads.finished.count == 1)
        #expect(server.requestedPaths.count { $0 == "/opening.mp4" } == 1)
    }

    @Test
    func aPieceThatNeverComesIsAProblemAndTryingAgainKeepsTheOthers() async throws {
        let server = try await convertingServer(try await TestVideo.shared.value)
        defer { server.stop() }
        server.change(to: { $0 == "/part4.m4s" ? .nonsense : .none })
        let downloads = try downloadsModel(server)
        await downloads.add([Self.film])
        #expect(await eventually { downloads.record(for: "one")?.state == .failed })
        server.change(to: { _ in .none })
        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 1 }, situation(downloads, server))
        #expect(server.requestedPaths.count { $0 == "/opening.mp4" } == 1)
    }

    private func convertingServer(_ video: TestVideo) async throws -> VideoServer {
        let source = """
        {"Id":"source","Container":"mkv","RunTimeTicks":\(video.seconds)0000000,"SupportsDirectPlay":false,"SupportsTranscoding":true,
        "TranscodingUrl":"/master.m3u8?PlaySessionId=play"}
        """
        return try await VideoServer(
            video: video,
            pages: [
                "/Users/Me": Data("{}".utf8),
                "/Items/one/PlaybackInfo": Data(#"{"MediaSources":[\#(source)]}"#.utf8),
                "/master.m3u8": Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\n\(VideoServer.playlistPath)".utf8)
            ],
            trouble: { $0.hasSuffix(".m4s") ? .delay(0.2) : .none }
        )
    }

    // MARK: Helpers

    /// Says where a download stopped, when one never finishes.
    private func situation(_ downloads: DownloadsModel, _ server: VideoServer) -> Comment {
        let record = downloads.record(for: "one")
        return """
        \(record.map { "\($0.state)" } ?? "gone"), \(record?.receivedBytes ?? 0) bytes, \
        waits for Wi-Fi: \(downloads.isWaitingForWiFi), \(downloads.errorMessage ?? "no message"), asked for \(server.requestedPaths)
        """
    }

    private func videoServer() async throws -> VideoServer {
        let path = "/Videos/one/stream"
        let source = #"{"Id":"source","Container":"mp4","Size":\#(file.count),"SupportsDirectPlay":true}"#
        return try await VideoServer(
            video: TestVideo(file: Data(), opening: Data(), parts: []),
            pages: [
                path: file,
                "/Users/Me": Data("{}".utf8),
                "/Items/one/PlaybackInfo": Data(#"{"MediaSources":[\#(source)]}"#.utf8)
            ],
            trouble: { $0 == path ? .bytesPerSecond(1_000_000) : .none }
        )
    }

    private static let film = JellyfinItem(
        id: "one", name: "One", type: "Movie", overview: nil, productionYear: nil,
        runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
    )

    private func downloadsPausedHalfway(_ server: VideoServer) async throws -> DownloadsModel {
        let downloads = try downloadsModel(server)
        await downloads.add([Self.film])
        #expect(await eventually { (downloads.record(for: "one")?.receivedBytes ?? 0) > 500_000 })
        downloads.pause(try #require(downloads.record(for: "one")))
        return downloads
    }

    private func downloadsModel(_ server: VideoServer) throws -> DownloadsModel {
        let credentials = CredentialStore(dataStore: MemoryCredentials())
        try credentials.save(StubServer.session(user: "ben", address: server.address("")))
        let account = AppState(
            credentialStore: credentials, defaults: defaults, locator: ServerLocator(urlSession: .shared, nearby: { [] }),
            purchaseStore: TestPurchaseStore(), downloadFolder: store.root
        ).account
        return DownloadsModel(
            account: account, choices: SavedChoices(defaults: defaults), store: store,
            // One at a time, as when the system does it.
            transfers: SystemTransfers(store: store, configuration: Self.oneAtATime),
            retryDelay: .milliseconds(200), freeBytes: { nil }, videoLength: { _ in nil }
        )
    }

    private static var oneAtATime: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 1
        return configuration
    }
}
