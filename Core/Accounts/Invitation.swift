import Foundation

/// Everything someone new needs to join a library, inside one link.
///
/// The link opens a web page that explains how to get the app. The details come after the `#`,
/// which browsers never send to the website.
public struct Invitation: Codable, Equatable, Identifiable, Sendable {
    private static let page = "https://benbaran.github.io/easyfin/invite.html"

    public let libraryName: String
    public let serverID: String
    /// Those that work from anywhere come first.
    public let addresses: [URL]
    public let username: String
    /// Works until the guest chooses their own.
    public let temporaryPassword: String

    public var id: String { "\(serverID)|\(username)|\(temporaryPassword)" }

    /// Whether the guest can watch from their own home.
    public var worksAnywhere: Bool { addresses.contains { !JellyfinURL.isHomeOnly($0) } }

    /// Short names, because the link should stay short. The web page reads them too.
    enum CodingKeys: String, CodingKey {
        case libraryName = "l"
        case serverID = "i"
        case addresses = "a"
        case username = "u"
        case temporaryPassword = "p"
    }

    public init(libraryName: String, serverID: String, addresses: [URL], username: String, temporaryPassword: String) {
        self.libraryName = libraryName
        self.serverID = serverID
        let unique = addresses.reduce(into: [URL]()) { if !$0.contains($1) { $0.append($1) } }
        self.addresses = unique.filter { !JellyfinURL.isHomeOnly($0) } + unique.filter(JellyfinURL.isHomeOnly)
        self.username = username
        self.temporaryPassword = temporaryPassword
    }

    /// The link to send.
    public var link: URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let details = try? encoder.encode(self) else { return nil }
        let code = details.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "\(Self.page)#\(code)")
    }

    public static func isInvitation(_ url: URL) -> Bool {
        url.scheme == "easyfin" && url.host == "invite"
    }

    /// Reads the link behind the web page's button. Returns `nil` when part of it is missing.
    public init?(opening url: URL) {
        guard Self.isInvitation(url),
              let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value else { return nil }
        let base64 = code.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padding = String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let details = Data(base64Encoded: base64 + padding),
              let invitation = try? JSONDecoder().decode(Invitation.self, from: details),
              !invitation.addresses.isEmpty,
              // Anyone can write a link, so only addresses that could be a library's are used.
              invitation.addresses.allSatisfy({ JellyfinURL.normalizedServerURL(from: $0.absoluteString) == $0 }),
              !invitation.serverID.isEmpty, !invitation.username.isEmpty else { return nil }
        self = invitation
    }

    /// Leaves out letters and numbers that look alike, in case someone types it.
    public static func makeTemporaryPassword() -> String {
        let characters = Array("abcdefghjkmnpqrstuvwxyz23456789")
        var generator = SystemRandomNumberGenerator()
        return String((0..<12).map { _ in characters[Int.random(in: characters.indices, using: &generator)] })
    }

    /// The name as a library accepts it, or `nil` when it can't be used.
    public static func accountName(from typed: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            // Keyboards type a curly one.
            .replacingOccurrences(of: "’", with: "'")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -'._@+"))
        guard !name.isEmpty, name != ".", name != "..", name.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return name
    }
}

public enum InvitationError: LocalizedError, Equatable, Sendable {
    case nameTaken
    case nameNotAllowed
    case alreadyUsed
    case alreadyJoined(String)
    case noAnswer(worksAnywhere: Bool)

    public var errorDescription: String? {
        switch self {
        case .nameTaken:
            "Someone in your library already has that name. Try adding a last name."
        case .nameNotAllowed:
            "That name can't be used. Try only letters, numbers, and spaces."
        case .alreadyUsed:
            "This invitation was already used or replaced. Ask for a new one."
        case .alreadyJoined(let name):
            "\(name) has already joined, so a new link isn't needed."
        case .noAnswer(worksAnywhere: true):
            "The library isn't answering. Check your connection, or try again later."
        case .noAnswer(worksAnywhere: false):
            "The library isn't answering. This invitation only works on the Wi-Fi where the library is, so try again there."
        }
    }
}

/// Someone with an account in the library.
public struct LibraryMember: Decodable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// Whether they ever signed in.
    public let hasJoined: Bool
    /// `nil` when the server doesn't say.
    public let access: LibraryAccess?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case lastSignIn = "LastLoginDate"
        case access = "Policy"
    }

    public init(id: String, name: String, hasJoined: Bool, access: LibraryAccess? = nil) {
        self.id = id
        self.name = name
        self.hasJoined = hasJoined
        self.access = access
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        hasJoined = try container.decodeIfPresent(String.self, forKey: .lastSignIn) != nil
        access = try? container.decode(LibraryAccess.self, forKey: .access)
    }
}

public extension JellyfinClient {
    /// Only the people who manage a library can add someone to it.
    func canInvite() async throws -> Bool {
        let user: UserPermissions = try await request(path: "Users/Me", query: [:])
        return user.policy?.isAdministrator == true
    }

    func members() async throws -> [LibraryMember] {
        try await request(path: "Users", query: [:])
    }

    /// Adds an ordinary account that can watch everything but change nothing.
    func addMember(named name: String, password: String) async throws -> LibraryMember {
        let isTaken = try await members().contains { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
        guard !isTaken else { throw InvitationError.nameTaken }
        do {
            return try await mutation(path: "Users/New", body: ["Name": name, "Password": password])
        } catch JellyfinClientError.requestFailed(400) {
            throw InvitationError.nameNotAllowed
        }
    }

    /// Gives someone else's account a new password.
    func resetPassword(ofMember memberID: String, to password: String) async throws {
        try await performMutation(path: "Users/Password", query: ["userId": memberID], body: ["NewPw": password])
    }

    func removeMember(_ memberID: String) async throws {
        try await delete(path: "Users/\(memberID)")
    }
}

public extension ServerLocator {
    /// Signs in with an invitation and replaces its password, so the link stops working.
    func join(
        _ invitation: Invitation,
        choosing password: String,
        deviceID: String
    ) async throws -> (session: JellyfinSession, server: DiscoveredServer) {
        guard let address = await preferredReachable(invitation.addresses, serverID: invitation.serverID) else {
            try Task.checkCancellation()
            throw InvitationError.noAnswer(worksAnywhere: invitation.worksAnywhere)
        }
        let server = try await identify(address)
        guard !server.isTooOld else { throw JellyfinClientError.serverTooOld }
        func signIn(with password: String) async throws -> JellyfinSession {
            try await JellyfinClient.signIn(
                serverURL: address,
                username: invitation.username,
                password: password,
                deviceID: deviceID,
                urlSession: urlSession
            )
        }
        do {
            let session = try await signIn(with: invitation.temporaryPassword)
            let client = urlSession.map { JellyfinClient(session: session, urlSession: $0) } ?? JellyfinClient(session: session)
            do {
                try await client.changePassword(from: invitation.temporaryPassword, to: password)
            } catch {
                try? await client.signOut()
                // The current password was just accepted, so the library doesn't allow new ones.
                throw error as? ProfileChangeError == .wrongPassword ? JellyfinClientError.requestFailed(403) : error
            }
            return (session, server)
        } catch JellyfinClientError.unauthorized {
            // An earlier try may have saved the chosen password, but lost its connection before hearing so.
            do {
                return (try await signIn(with: password), server)
            } catch JellyfinClientError.unauthorized {
                throw InvitationError.alreadyUsed
            }
        }
    }
}
