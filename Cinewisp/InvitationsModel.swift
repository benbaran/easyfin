#if os(iOS)
import Foundation
import Observation

/// Invites people to the library, for whoever manages it.
@MainActor
@Observable
final class InvitationsModel {
    private static let key = "easyfin.invitedMembers"

    /// People invited from this device who haven't joined yet.
    private(set) var waiting: [LibraryMember] = []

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

    func isAllowed() async -> Bool {
        guard let client = account.client else { return false }
        if AppState.samples != nil { return true }
        return (try? await client.canInvite()) ?? false
    }

    /// Whether the library has an address that works outside the home.
    var worksAnywhere: Bool { addresses.contains { !JellyfinURL.isHomeOnly($0) } }

    func loadWaiting() async throws {
        let members = if let samples = AppState.samples {
            samples.members
        } else {
            try await account.client?.members() ?? []
        }
        waiting = members.filter { invitedIDs.contains($0.id) && !$0.hasJoined }
        invitedIDs.subtract(members.filter(\.hasJoined).map(\.id))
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
            try await account.client?.resetPassword(ofMember: member.id, to: password)
        }
        return try invitation(for: member, password: password)
    }

    /// Removes the account that was made for someone who hasn't joined.
    func cancel(_ member: LibraryMember) async throws {
        if let samples = AppState.samples {
            samples.members.removeAll { $0.id == member.id }
        } else {
            // They may have joined since the list was loaded, and then it's their account.
            try await loadWaiting()
            guard waiting.contains(where: { $0.id == member.id }) else { return }
            try await account.client?.removeMember(member.id)
        }
        invitedIDs.remove(member.id)
        waiting.removeAll { $0.id == member.id }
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
