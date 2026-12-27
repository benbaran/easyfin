@testable import CinewispCore
import Foundation
import Testing

struct ArtworkCacheTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private static let picture = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
    ) ?? Data()

    @Test
    func reusesPicturesFromMemoryAndDisk() async throws {
        let downloads = Counter()
        let cache = ArtworkCache(directory: directory)
        try await load("poster", from: cache, counting: downloads)
        try await load("poster", from: cache, counting: downloads)
        #expect(await downloads.count == 1)

        let relaunched = ArtworkCache(directory: directory)
        #expect(try await load("poster", from: relaunched, counting: downloads) == Self.picture)
        #expect(await downloads.count == 1)
        try await load("changed poster", from: relaunched, counting: downloads)
        #expect(await downloads.count == 2)
        await cache.removeAll()
    }

    @Test
    func keepsProfilesApartAndRemovesOnlyTheChosenOne() async throws {
        let downloads = Counter()
        let cache = ArtworkCache(directory: directory)
        try await load("poster", profile: "one", from: cache, counting: downloads)
        try await load("poster", profile: "two", from: cache, counting: downloads)
        #expect(await downloads.count == 2)

        await cache.removePictures(forProfile: "one")
        try await load("poster", profile: "two", from: cache, counting: downloads)
        #expect(await downloads.count == 2)
        try await load("poster", profile: "one", from: cache, counting: downloads)
        #expect(await downloads.count == 3)

        await cache.removeAll()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test
    func doesNotSaveAPictureThatArrivesAfterSignOut() async throws {
        let cache = ArtworkCache(directory: directory)
        let data = try await cache.data(for: "poster", profileID: "one") {
            await cache.removeAll()
            return Self.picture
        }
        #expect(data == Self.picture)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test
    func doesNotSaveSomethingThatIsNotAPicture() async throws {
        let cache = ArtworkCache(directory: directory)
        _ = try await cache.data(for: "poster", profileID: "one") { Data("not a picture".utf8) }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test
    func staysWithinItsDiskLimit() async throws {
        let limit = Self.picture.count * 4
        let cache = ArtworkCache(directory: directory, diskLimit: limit)
        for number in 0..<20 {
            try await load("poster \(number)", from: cache, counting: Counter())
        }
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?.allObjects as? [URL]
        let count = (files ?? []).filter { !$0.hasDirectoryPath }.count
        #expect((1...4).contains(count))
        await cache.removeAll()
    }

    @Test
    func keepsThePicturesThatWereUsedLast() async throws {
        let downloads = Counter()
        let size = Self.picture.count
        let cache = ArtworkCache(directory: directory, memoryLimit: 1, diskLimit: size * 4)
        for number in 0..<4 {
            try await load("poster \(number)", from: cache, counting: downloads)
            try await Task.sleep(for: .milliseconds(20))
        }
        // The oldest one is still in use, even though a new launch has nothing in memory.
        let relaunched = ArtworkCache(directory: directory, diskLimit: size * 4)
        try await load("poster 0", from: relaunched, counting: downloads)
        try await Task.sleep(for: .milliseconds(20))
        try await load("poster 4", from: relaunched, counting: downloads)
        #expect(await downloads.count == 5)

        let later = ArtworkCache(directory: directory, diskLimit: size * 4)
        try await load("poster 0", from: later, counting: downloads)
        #expect(await downloads.count == 5)
        try await load("poster 1", from: later, counting: downloads)
        #expect(await downloads.count == 6)
        await cache.removeAll()
    }

    @Test
    func aPictureThatWasPreparedNeedsNoDownload() async throws {
        let downloads = Counter()
        let cache = ArtworkCache(directory: directory)
        for _ in 0..<2 {
            try await cache.prepare("poster", profileID: "one") {
                await downloads.increment()
                return Self.picture
            }
        }
        #expect(await downloads.count == 1)
        #expect(try await load("poster", from: cache, counting: downloads) == Self.picture)
        #expect(await downloads.count == 1)
        await cache.removeAll()
    }

    @Test
    func preparingWaitsForPicturesOnScreen() async throws {
        let cache = ArtworkCache(directory: directory)
        let (gate, open) = AsyncStream<Void>.makeStream()
        let (started, start) = AsyncStream<Void>.makeStream()
        let order = Order()
        let visible = Task {
            try await cache.data(for: "visible", profileID: "one") {
                start.yield()
                for await _ in gate { break }
                await order.append("visible")
                return Self.picture
            }
        }
        for await _ in started { break }
        let early = Task {
            try await cache.prepare("early", profileID: "one") {
                await order.append("early")
                return Self.picture
            }
        }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await order.names.isEmpty)
        open.yield()
        _ = try await visible.value
        try await early.value
        #expect(await order.names == ["visible", "early"])
        await cache.removeAll()
    }

    @discardableResult
    private func load(
        _ key: String,
        profile: String = "one",
        from cache: ArtworkCache,
        counting downloads: Counter
    ) async throws -> Data {
        try await cache.data(for: key, profileID: profile) {
            await downloads.increment()
            return Self.picture
        }
    }
}

private actor Order {
    private(set) var names: [String] = []

    func append(_ name: String) {
        names.append(name)
    }
}

private actor Counter {
    private(set) var count = 0

    func increment() {
        count += 1
    }
}
