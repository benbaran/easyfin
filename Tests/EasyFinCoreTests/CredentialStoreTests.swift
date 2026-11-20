@testable import EasyFinCore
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
    func propagatesMalformedStoredDataAndStorageErrors() {
        let malformedStore = CredentialStore(dataStore: MemoryCredentialDataStore(data: Data("invalid".utf8)))
        #expect(throws: DecodingError.self) {
            try malformedStore.load()
        }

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
