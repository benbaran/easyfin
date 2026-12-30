#if os(iOS)
import CinewispCore
import Foundation
import Observation

/// Invites people to the library, for whoever manages it.
@MainActor
@Observable
final class InvitationsModel {
    private static let key = "easyfin.invitedMembers"

    /// People invited from this device who haven't joined yet.
    private(set) var waiting: [LibraryMember] = []
    /// People invited from this device who have joined.
    private(set) var joined: [LibraryMember] = []

    private let account: AccountModel
    private let defaults: UserDefaults
    /// Which accounts these invitations created, so nobody else's is ever changed or removed here.
    private var invitedIDs: Set<String> {
        didSet { defaults.set(invitedIDs.sorted(), forKey: Self.key) }
    }

    init(account: AccountModel, defaults: UserDefaults) {
        self.account = account
        self.defaults = defaults
        invitedIDs = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    /// - Returns: `nil` when the library doesn't say.
    func isAllowed() async -> Bool? {
        guard let client = account.client else { return nil }
        if let samples = AppState.samples { return samples.managesLibrary }
        return try? await client.canInvite()
    }

    /// Forgets the lists, because they belong to another library or another person.
    func clear() {
        waiting = []
        joined = []
    }

    /// Whether the library has an address that works outside the home.
    var worksAnywhere: Bool { addresses.contains { !JellyfinURL.isHomeOnly($0) } }

    func load() async throws {
        let members = if let samples = AppState.samples {
            samples.members
        } else {
            try await account.client?.members() ?? []
        }
        let invited = members.filter { AppState.samples != nil || invitedIDs.contains($0.id) }
        waiting = invited.filter { !$0.hasJoined }
        joined = invited.filter(\.hasJoined)
    }

    func invite(_ typedName: String) async throws -> Invitation {
        guard let name = Invitation.accountName(from: typedName) else { throw InvitationError.nameNotAllowed }
        let password = Invitation.makeTemporaryPassword()
        let member: LibraryMember
        if let samples = AppState.samples {
            member = LibraryMember(id: UUID().uuidString, name: name, hasJoined: false)
            samples.members.append(member)
        } else {
            guard let client = account.client else { throw JellyfinClientError.unauthorized }
            member = try await client.addMember(named: name, password: password)
        }
        invitedIDs.insert(member.id)
        waiting.append(member)
        return try invitation(for: member, password: password)
    }

    /// Makes a new link for someone, which replaces the one they had.
    func inviteAgain(_ member: LibraryMember) async throws -> Invitation {
        let password = Invitation.makeTemporaryPassword()
        if AppState.samples == nil {
            // They may have joined since the list was loaded, and then the password is their own.
            try await load()
            guard waiting.contains(where: { $0.id == member.id }) else { throw InvitationError.alreadyJoined(member.name) }
            try await account.client?.resetPassword(ofMember: member.id, to: password)
        }
        return try invitation(for: member, password: password)
    }

    /// Removes the account that was made for someone who hasn't joined.
    func cancel(_ member: LibraryMember) async throws {
        if AppState.samples == nil {
            // They may have joined since the list was loaded, and then it's their account.
            try await load()
            guard waiting.contains(where: { $0.id == member.id }) else { return }
        }
        try await remove(member)
    }

    /// Deletes someone's account, and what the library remembers about them.
    func remove(_ member: LibraryMember) async throws {
        if let samples = AppState.samples {
            samples.members.removeAll { $0.id == member.id }
        } else {
            guard invitedIDs.contains(member.id), let client = account.client else { return }
            do {
                try await client.removeMember(member.id)
            } catch JellyfinClientError.requestFailed(404) {
                // Someone already removed it another way.
            }
        }
        invitedIDs.remove(member.id)
        waiting.removeAll { $0.id == member.id }
        joined.removeAll { $0.id == member.id }
    }

    private var addresses: [URL] {
        guard let session = account.session else { return [] }
        let server = account.server
        return [server?.awayAddress, session.address, session.serverURL, server?.address].compactMap { $0 }
    }

    private func invitation(for member: LibraryMember, password: String) throws -> Invitation {
        guard let server = account.server else { throw JellyfinClientError.invalidResponse }
        return Invitation(
            libraryName: server.name,
            serverID: server.id,
            addresses: addresses,
            username: member.name,
            temporaryPassword: password
        )
    }
}
#endif
