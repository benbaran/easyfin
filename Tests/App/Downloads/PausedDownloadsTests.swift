@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// Pauses real downloads over a real connection, because only the system knows whether they can go on.
@MainActor
@Suite(.timeLimit(.minutes(2)))
struct PausedDownloadsTests {
    private let defaults = UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)") ?? .standard
    private let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))
    /// Begins with empty bytes, so nothing takes it for a movie with a header.
    private let file = Data(count: 16) + Data((0..<4_000_000).map { UInt8(truncatingIfNeeded: $0 / 1_000) })

    @Test
    func aVideoTheServerConvertsGoesOnWhereItWasPaused() async throws {
        let server = try await videoServer(.converting(bytesPerSecond: 1_000_000), isConverted: true)
        defer { server.stop() }
        let downloads = try await pausedDownloads(server)
        #expect(await stays(for: .seconds(1)) { downloads.record(for: "one")?.state == .paused })

        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 1 })
        try expectWholeFile(in: downloads)
        #expect(server.requestedPaths.filter { $0 == Self.convertedPath }.count == 1)
    }

    @Test
    func anOriginalVideoGoesOnWhereItWasPausedEvenRightAway() async throws {
        let server = try await videoServer(.bytesPerSecond(1_000_000), isConverted: false)
        defer { server.stop() }
        let downloads = try await pausedDownloads(server)

        // Its place may still be on its way to the disk.
        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 1 })
        try expectWholeFile(in: downloads)
        #expect(server.requestedStarts.count == 1)
        #expect(server.requestedStarts.allSatisfy { $0 > 0 })
    }

    @Test
    func aPausedVideoStartsAgainByItselfWhenTheServerStoppedMeanwhile() async throws {
        let server = try await videoServer(.converting(bytesPerSecond: 1_000_000), isConverted: true)
        defer { server.stop() }
        let downloads = try await pausedDownloads(server)
        server.stop()
        #expect(await stays(for: .seconds(1)) { downloads.record(for: "one")?.state == .paused })

        try await server.start()
        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 1 })
        try expectWholeFile(in: downloads)
    }

    @Test
    func aPausedVideoLetsTheNextOnesPass() async throws {
        let server = try await videoServer(.converting(bytesPerSecond: 1_000_000), isConverted: true)
        defer { server.stop() }
        let downloads = try await pausedDownloads(server, followedBy: ["two"])
        #expect(await eventually { downloads.record(for: "two")?.state == .finished })
        #expect(downloads.record(for: "one")?.state == .paused)

        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.finished.count == 2 })
        try expectWholeFile(in: downloads)
        #expect(server.requestedPaths.filter { $0 == Self.convertedPath }.count == 1)
    }

    @Test
    func removingAPausedVideoStopsItForGood() async throws {
        let server = try await videoServer(.converting(bytesPerSecond: 1_000_000), isConverted: true)
        defer { server.stop() }
        let downloads = try await pausedDownloads(server)
        downloads.remove(downloads.visible)
        #expect(await stays(for: .seconds(1)) { downloads.visible.isEmpty && downloads.errorMessage == nil })
    }

    nonisolated private static let convertedPath = "/converted.mp4"
    nonisolated private static let originalPath = "/Videos/one/stream"

    private func videoServer(_ trouble: VideoServer.Trouble, isConverted: Bool) async throws -> VideoServer {
        let answer = isConverted
            ? #"{"Id":"source","Container":"mkv","SupportsTranscoding":true,"TranscodingUrl":"\#(Self.convertedPath)"}"#
            : #"{"Id":"source","Container":"mp4","Size":\#(file.count),"SupportsDirectPlay":true}"#
        return try await VideoServer(
            video: TestVideo(file: Data(), opening: Data(), parts: []),
            pages: [
                Self.convertedPath: file,
                Self.originalPath: file,
                "/Users/Me": Data("{}".utf8),
                "/Items/one/PlaybackInfo": Data(#"{"MediaSources":[\#(answer)]}"#.utf8),
                "/Items/two/PlaybackInfo": Data(
                    #"{"MediaSources":[{"Id":"source","Container":"mp4","Size":5,"SupportsDirectPlay":true}]}"#.utf8
                ),
                "/Videos/two/stream": Data("video".utf8)
            ],
            trouble: { [Self.convertedPath, Self.originalPath].contains($0) ? trouble : .none }
        )
    }

    /// Like the system's own downloads, where the next video waits for the one before it.
    nonisolated private static func oneAtATime(_ number: Int) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 1
        return configuration
    }

    /// Downloads a video, and pauses it partway.
    private func pausedDownloads(_ server: VideoServer, followedBy others: [String] = []) async throws -> DownloadsModel {
        let credentials = CredentialStore(dataStore: MemoryCredentials())
        try credentials.save(StubServer.session(user: "ben", address: server.address("")))
        let account = AppState(credentialStore: credentials, defaults: defaults).account
        let downloads = DownloadsModel(
            account: account, choices: SavedChoices(defaults: defaults), store: store,
            transfers: SystemTransfers(store: store, configuration: Self.oneAtATime), freeBytes: { nil }, videoLength: { _ in nil }
        )
        await downloads.add((["one"] + others).map {
            JellyfinItem(
                id: $0, name: $0, type: "Movie", overview: nil, productionYear: nil,
                runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
            )
        })
        #expect(await eventually { (downloads.record(for: "one")?.receivedBytes ?? 0) > 500_000 })
        downloads.pause(try #require(downloads.record(for: "one")))
        return downloads
    }

    private func expectWholeFile(in downloads: DownloadsModel) throws {
        let record = try #require(downloads.record(for: "one"))
        #expect(try Data(contentsOf: store.videoURL(for: record.id)) == file)
    }
}
