import Foundation

public struct JellyfinSession: Codable, Equatable, Sendable {
    public let serverURL: URL
    public private(set) var accessToken: String
    public let userID: String
    public let username: String
    /// Which server this belongs to. Two homes can use the same address. Early versions didn't save it.
    public private(set) var serverID: String?
    /// Where the server answers now, when that isn't where the person signed in.
    private var otherAddress: URL?

    public init(serverURL: URL, accessToken: String, userID: String, username: String) {
        self.serverURL = serverURL
        self.accessToken = accessToken
        self.userID = userID
        self.username = username
    }

    /// Where to send requests. `serverURL` stays the same, because it identifies the profile.
    public var address: URL { otherAddress ?? serverURL }

    public func at(_ server: DiscoveredServer) -> JellyfinSession {
        var session = self
        session.serverID = server.id
        return session
    }

    /// For an address where someone else's server answers, which shouldn't see the sign-in.
    public var withoutAccess: JellyfinSession {
        var session = self
        session.accessToken = ""
        return session
    }

    public func using(_ address: URL) -> JellyfinSession {
        var session = self
        session.otherAddress = address == serverURL ? nil : address
        return session
    }
}

extension KeyedDecodingContainer where Key == JellyfinItem.CodingKeys {
    /// Servers sometimes leave out a name, and one such title shouldn't hide all the others.
    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        if key == .name {
            return try decodeIfPresent(type, forKey: key) ?? "Untitled"
        }
        guard let value = try decodeIfPresent(type, forKey: key) else {
            throw DecodingError.valueNotFound(type, .init(codingPath: codingPath + [key], debugDescription: "An item needs one."))
        }
        return value
    }
}

public struct SavedProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let serverName: String
    public let session: JellyfinSession
    public let lastUsed: Date

    public init(
        serverName: String,
        session: JellyfinSession,
        lastUsed: Date = .now
    ) {
        self.id = Self.identifier(for: session)
        self.serverName = serverName
        self.session = session
        self.lastUsed = lastUsed
    }

    public static func identifier(for session: JellyfinSession) -> String {
        "\(session.serverURL.absoluteString)|\(session.userID)"
    }
}
