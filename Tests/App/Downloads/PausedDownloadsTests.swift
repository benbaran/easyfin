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
        #expect(await eventually { downloads.finished.count == 1 })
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
        #expect(await eventually { downloads.finished.count == 1 })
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

    private func downloadsPausedHalfway(_ server: VideoServer) async throws -> DownloadsModel {
        let credentials = CredentialStore(dataStore: MemoryCredentials())
        try credentials.save(StubServer.session(user: "ben", address: server.address("")))
        let account = AppState(
            credentialStore: credentials, defaults: defaults, locator: ServerLocator(urlSession: .shared, nearby: { [] }),
            purchaseStore: TestPurchaseStore(), downloadFolder: store.root
        ).account
        let downloads = DownloadsModel(
            account: account, choices: SavedChoices(defaults: defaults), store: store,
            transfers: SystemTransfers(store: store, configuration: .ephemeral), freeBytes: { nil }, videoLength: { _ in nil }
        )
        await downloads.add([JellyfinItem(
            id: "one", name: "One", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )])
        #expect(await eventually { (downloads.record(for: "one")?.receivedBytes ?? 0) > 500_000 })
        downloads.pause(try #require(downloads.record(for: "one")))
        return downloads
    }
}
