@testable import CinewispCore
import Foundation
import Testing

@Suite
struct CredentialStoreTests {
    @Test
    func persistsLoadsAndDeletesSession() throws {
        let dataStore = MemoryCredentialDataStore()
        let store = CredentialStore(dataStore: dataStore)
        let session = JellyfinSession(
            serverURL: try #require(URL(string: "https://jellyfin.example")),
            accessToken: "token",
            userID: "user",
            username: "viewer"
        )

        #expect(try store.load() == nil)
        try store.save(session)
        #expect(try store.load() == session)
        try store.delete()
        #expect(try store.load() == nil)
    }

    @Test
    func storesAndSwitchesMultipleProfiles() throws {
        let store = CredentialStore(dataStore: MemoryCredentialDataStore())
        let first = JellyfinSession(
            serverURL: try #require(URL(string: "https://home.example")),
            accessToken: "home-token",
            userID: "parent",
            username: "Parent"
        )
        let second = JellyfinSession(
            serverURL: try #require(URL(string: "https://cabin.example")),
            accessToken: "cabin-token",
            userID: "guest",
            username: "Guest"
        )

        try store.save(first, serverName: "Home")
        try store.save(second, serverName: "Cabin")
        #expect(try store.loadProfiles().count == 2)
        #expect(try store.load() == second)

        #expect(try store.activate(SavedProfile.identifier(for: first)) == first)
        #expect(try store.load() == first)

        #expect(try store.remove(SavedProfile.identifier(for: first)) == second)
        #expect(try store.loadProfiles().map(\.session) == [second])
    }

    @Test
    func aNewAddressKeepsTheSameProfiles() throws {
        let store = CredentialStore(dataStore: MemoryCredentialDataStore())
        let old = try #require(URL(string: "https://old.example"))
        let new = try #require(URL(string: "https://new.example"))
        for user in ["ana", "ben", "cam"] {
            try store.save(JellyfinSession(serverURL: old, accessToken: user, userID: user, username: user), serverName: "Home")
        }
        let before = try store.loadProfiles()
        try store.setAddress(new, forProfiles: [before[0].id, before[2].id])

        let after = try store.loadProfiles()
        #expect(after.map(\.id) == before.map(\.id))
        #expect(after.map(\.lastUsed) == before.map(\.lastUsed))
        #expect(after.map(\.session.address) == [new, old, new])
        #expect(try store.load()?.address == new)
    }

    @Test
    func migratesLegacySessionToProfileVault() throws {
        let session = JellyfinSession(
            serverURL: try #require(URL(string: "https://jellyfin.example")),
            accessToken: "token",
            userID: "user",
            username: "viewer"
        )
        let dataStore = MemoryCredentialDataStore(data: try JSONEncoder().encode(session))
        let store = CredentialStore(dataStore: dataStore)

        #expect(try store.load() == session)
        #expect(try store.loadProfiles().count == 1)
    }

    @Test
    func propagatesMalformedStoredDataAndStorageErrors() {
        let malformedStore = CredentialStore(dataStore: MemoryCredentialDataStore(data: Data("invalid".utf8)))
        #expect(throws: DecodingError.self) {
            try malformedStore.load()
        }
        let session = JellyfinSession(
            serverURL: URL(string: "https://jellyfin.example")!,
            accessToken: "token",
            userID: "user",
            username: "viewer"
        )
        #expect(throws: Never.self) { try malformedStore.save(session) }
        #expect((try? malformedStore.load()) == session)

        let failingStore = CredentialStore(dataStore: MemoryCredentialDataStore(error: TestStorageError.failed))
        #expect(throws: TestStorageError.self) {
            try failingStore.load()
        }
        #expect(throws: TestStorageError.self) {
            try failingStore.save(JellyfinSession(
                serverURL: URL(string: "https://jellyfin.example")!,
                accessToken: "token",
                userID: "user",
                username: "viewer"
            ))
        }
        #expect(throws: TestStorageError.self) {
            try failingStore.delete()
        }
    }
}

private enum TestStorageError: Error {
    case failed
}

private final class MemoryCredentialDataStore: CredentialDataStoring, @unchecked Sendable {
    private var data: Data?
    private let error: TestStorageError?

    init(data: Data? = nil, error: TestStorageError? = nil) {
        self.data = data
        self.error = error
    }

    func load() throws -> Data? {
        if let error { throw error }
        return data
    }

    func save(_ data: Data) throws {
        if let error { throw error }
        self.data = data
    }

    func delete() throws {
        if let error { throw error }
        data = nil
    }
}
