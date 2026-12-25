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

private actor Counter {
    private(set) var count = 0

    func increment() {
        count += 1
    }
}
