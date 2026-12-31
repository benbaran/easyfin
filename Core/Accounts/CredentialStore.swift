import Foundation

public struct CredentialStore: Sendable {
    private let dataStore: any CredentialDataStoring

    public init() {
        dataStore = KeychainCredentialDataStore()
    }

    /// - Parameter dataStore: Where sign-ins are kept, when that isn't the Keychain.
    public init(dataStore: any CredentialDataStoring) {
        self.dataStore = dataStore
    }

    public func load() throws -> JellyfinSession? {
        let vault = try loadVault()
        return vault.profiles.first(where: { $0.id == vault.activeID })?.session
            ?? vault.profiles.first?.session
    }

    public func loadProfiles() throws -> [SavedProfile] {
        try loadVault().profiles.sorted { $0.lastUsed > $1.lastUsed }
    }

    public func save(_ session: JellyfinSession, serverName: String = "Media Server") throws {
        var vault: CredentialVault
        do {
            vault = try loadVault()
        } catch is DecodingError {
            // Unreadable sign-ins would otherwise stop every new one from being saved.
            vault = CredentialVault(activeID: nil, profiles: [])
        }
        let profile = SavedProfile(serverName: serverName, session: session)
        vault.profiles.removeAll { $0.id == profile.id }
        vault.profiles.insert(profile, at: 0)
        vault.activeID = profile.id
        try save(vault)
    }

    public func activate(_ profileID: String) throws -> JellyfinSession? {
        var vault = try loadVault()
        guard let profile = vault.profiles.first(where: { $0.id == profileID }) else {
            return nil
        }
        vault.activeID = profileID
        vault.profiles.removeAll { $0.id == profileID }
        vault.profiles.insert(
            SavedProfile(serverName: profile.serverName, session: profile.session),
            at: 0
        )
        try save(vault)
        return profile.session
    }

    /// Remembers where the server of these profiles answers now. They stay the same profiles, with everything saved for them.
    public func setAddress(_ address: URL, forProfiles profileIDs: Set<String>) throws {
        var vault = try loadVault()
        vault.profiles = vault.profiles.map { profile in
            guard profileIDs.contains(profile.id) else { return profile }
            return SavedProfile(
                serverName: profile.serverName,
                session: profile.session.using(address),
                lastUsed: profile.lastUsed
            )
        }
        try save(vault)
    }

    public func remove(_ profileID: String) throws -> JellyfinSession? {
        var vault = try loadVault()
        let wasActive = vault.activeID == profileID
        vault.profiles.removeAll { $0.id == profileID }
        if wasActive {
            vault.activeID = vault.profiles.max {
                $0.lastUsed < $1.lastUsed
            }?.id
        }
        if vault.profiles.isEmpty {
            try delete()
            return nil
        }
        try save(vault)
        return vault.profiles.first(where: { $0.id == vault.activeID })?.session
    }

    public func delete() throws {
        try dataStore.delete()
    }

    private func loadVault() throws -> CredentialVault {
        guard let data = try dataStore.load() else {
            return CredentialVault(activeID: nil, profiles: [])
        }
        if let vault = try? JSONDecoder().decode(CredentialVault.self, from: data) {
            return vault
        }
        let legacySession = try JSONDecoder().decode(JellyfinSession.self, from: data)
        let profile = SavedProfile(serverName: "Media Server", session: legacySession)
        let vault = CredentialVault(activeID: profile.id, profiles: [profile])
        try save(vault)
        return vault
    }

    private func save(_ vault: CredentialVault) throws {
        try dataStore.save(JSONEncoder().encode(vault))
    }
}

private struct CredentialVault: Codable, Sendable {
    var activeID: String?
    var profiles: [SavedProfile]
}

public protocol CredentialDataStoring: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
    func delete() throws
}
