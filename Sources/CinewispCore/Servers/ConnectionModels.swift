import Foundation

public struct SavedServer: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var address: URL
    public var lastConnected: Date
    /// Earlier addresses. A home server's address can change when its router restarts.
    public var previousAddresses: [URL]?
    /// Typed by the person, for watching from somewhere else.
    public var awayAddress: URL?

    public init(
        id: String,
        name: String,
        address: URL,
        lastConnected: Date = .now,
        previousAddresses: [URL]? = nil,
        awayAddress: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.lastConnected = lastConnected
        self.previousAddresses = previousAddresses
        self.awayAddress = awayAddress
    }

    /// Everywhere this server has answered, most likely first.
    public var addresses: [URL] {
        [address] + [awayAddress].compactMap { $0 } + (previousAddresses ?? [])
    }
}

public struct DiscoveredServer: Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let address: URL
    public let version: String?

    public init(id: String, name: String, address: URL, version: String?) {
        self.id = id
        self.name = name
        self.address = address
        self.version = version
    }

    /// Older versions don't answer several of the app's questions, such as what to continue watching.
    static let oldestSupportedVersion = "10.9"

    public var isTooOld: Bool {
        version.map { $0.compare(Self.oldestSupportedVersion, options: .numeric) == .orderedAscending } ?? false
    }
}

public struct QuickConnectRequest: Equatable, Sendable {
    public let code: String
    public let secret: String

    public init(code: String, secret: String) {
        self.code = code
        self.secret = secret
    }
}

struct ServerDiscoveryInfo: Decodable {
    let address: String
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case address = "Address"
        case id = "Id"
        case name = "Name"
    }
}

struct PublicSystemInfo: Decodable {
    let serverName: String?
    let version: String?
    let productName: String?
    let id: String?
    let startupWizardCompleted: Bool?

    enum CodingKeys: String, CodingKey {
        case serverName = "ServerName"
        case version = "Version"
        case productName = "ProductName"
        case id = "Id"
        case startupWizardCompleted = "StartupWizardCompleted"
    }
}

struct QuickConnectResult: Decodable {
    let authenticated: Bool
    let secret: String
    let code: String

    enum CodingKeys: String, CodingKey {
        case authenticated = "Authenticated"
        case secret = "Secret"
        case code = "Code"
    }
}
