import Foundation

public struct CredentialStore: Sendable {
    private let dataStore: any CredentialDataStoring

    public init() {
        dataStore = KeychainCredentialDataStore()
    }

    init(dataStore: any CredentialDataStoring) {
        self.dataStore = dataStore
    }

    public func load() throws -> JellyfinSession? {
        guard let data = try dataStore.load() else { return nil }
        return try JSONDecoder().decode(JellyfinSession.self, from: data)
    }

    public func save(_ session: JellyfinSession) throws {
        let data = try JSONEncoder().encode(session)
        try dataStore.save(data)
    }

    public func delete() throws {
        try dataStore.delete()
    }
}

protocol CredentialDataStoring: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
    func delete() throws
}
