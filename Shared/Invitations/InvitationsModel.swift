#if !os(tvOS)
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
    /// What there is to share.
    private(set) var libraries: [SharedLibrary] = []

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
        try? await account.ask { try await $0.canInvite() }
    }

    /// Forgets the lists, because they belong to another library or another person.
    func clear() {
        waiting = []
        joined = []
        libraries = []
    }

    /// Whether the library has an address that works outside the home.
    var worksAnywhere: Bool { addresses.contains { !JellyfinURL.isHomeOnly($0) } }

    func load() async throws {
        let members = try await account.ask { client in
            let libraries = try await client.sharedLibraries()
            let members = try await client.members()
            self.libraries = libraries
            return members
        }
        let invited = members.filter { invitedIDs.contains($0.id) }
        waiting = invited.filter { !$0.hasJoined }
        joined = invited.filter(\.hasJoined)
    }

    /// The libraries someone can watch, in words.
    func summary(of access: LibraryAccess) -> String {
        guard access != .everything else { return "Everything" }
        let names = libraries.filter(access.includes).map(\.name)
        return names.isEmpty ? "Nothing" : names.formatted(.list(type: .and))
    }

    func invite(_ typedName: String, toWatch access: LibraryAccess = .everything) async throws -> Invitation {
        guard let name = Invitation.accountName(from: typedName) else { throw InvitationError.nameNotAllowed }
        let password = Invitation.makeTemporaryPassword()
        let member: LibraryMember
        do {
            member = try await account.ask { try await add(name, password: password, access: access, to: $0) }
        } catch {
            // An account that was made but couldn't be finished belongs in the list, where it can be changed or removed.
            try? await load()
            throw error
        }
        waiting.append(member)
        return try invitation(for: member, password: password)
    }

    private func add(
        _ name: String, password: String, access: LibraryAccess, to client: JellyfinClient
    ) async throws -> LibraryMember {
        let member = try await client.addMember(named: name, password: password)
        // The account exists now, whoever is watching. Only what's remembered here can be removed later.
        invitedIDs.insert(member.id)
        guard access != .everything else { return member }
        do {
            try await client.setAccess(access, ofMember: member.id)
        } catch {
            // A new account can watch everything, which isn't what was chosen.
            if (try? await client.removeMember(member.id)) != nil {
                invitedIDs.remove(member.id)
            }
            throw error
        }
        return LibraryMember(id: member.id, name: member.name, hasJoined: false, access: access)
    }

    /// Makes a new link for someone, which replaces the one they had.
    func inviteAgain(_ member: LibraryMember) async throws -> Invitation {
        let password = Invitation.makeTemporaryPassword()
        // They may have joined since the list was loaded, and then the password is their own.
        try await load()
        guard waiting.contains(where: { $0.id == member.id }) else { throw InvitationError.alreadyJoined(member.name) }
        try await account.ask { try await $0.resetPassword(ofMember: member.id, to: password) }
        return try invitation(for: member, password: password)
    }

    /// Changes what someone who was invited can watch, from now on.
    func setAccess(_ access: LibraryAccess, of member: LibraryMember) async throws {
        guard invitedIDs.contains(member.id) else { return }
        try await account.ask { try await $0.setAccess(access, ofMember: member.id) }
        try await load()
    }

    /// Removes the account that was made for someone who hasn't joined.
    func cancel(_ member: LibraryMember) async throws {
        // They may have joined since the list was loaded, and then it's their account.
        try await load()
        guard waiting.contains(where: { $0.id == member.id }) else { return }
        try await remove(member)
    }

    /// Deletes someone's account, and what the library remembers about them.
    func remove(_ member: LibraryMember) async throws {
        guard invitedIDs.contains(member.id) else { return }
        do {
            try await account.ask { try await $0.removeMember(member.id) }
        } catch JellyfinClientError.requestFailed(404) {
            // Someone already removed it another way.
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
