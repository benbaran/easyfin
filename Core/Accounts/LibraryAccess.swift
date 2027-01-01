import Foundation

/// What someone may watch.
public enum LibraryAccess: Hashable, Sendable {
    /// Also whatever is added later.
    case everything
    case only(Set<String>)

    public func includes(_ library: SharedLibrary) -> Bool {
        switch self {
        case .everything: true
        case .only(let identifiers): identifiers.contains(library.id)
        }
    }
}

extension LibraryAccess: Decodable {
    private enum CodingKeys: String, CodingKey {
        case everything = "EnableAllFolders"
        case some = "EnabledFolders"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let identifiers = try container.decodeIfPresent([String].self, forKey: .some) ?? []
        self = try container.decode(Bool.self, forKey: .everything) ? .everything : .only(Set(identifiers.map(SharedLibrary.identifier)))
    }
}

/// Part of the server that someone can be given or not, such as Movies.
public struct SharedLibrary: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    private let kind: String?

    /// Collections and playlists only show what someone may watch anyway, so nobody has to choose them.
    var isChoice: Bool { !["boxsets", "playlists"].contains(kind ?? "") }

    private enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case kind = "CollectionType"
    }

    public init(id: String, name: String, kind: String? = nil) {
        self.id = Self.identifier(id)
        self.name = name
        self.kind = kind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            kind: try container.decodeIfPresent(String.self, forKey: .kind)
        )
    }

    /// Servers write the same one with and without dashes.
    static func identifier(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: "").lowercased()
    }
}

private struct SharedLibraries: Decodable {
    let items: [SharedLibrary]

    enum CodingKeys: String, CodingKey {
        case items = "Items"
    }
}

public extension JellyfinClient {
    /// The libraries to choose from when sharing. Only people who manage the server may ask.
    func sharedLibraries() async throws -> [SharedLibrary] {
        try await allFolders().filter(\.isChoice)
    }

    /// Lets someone watch these libraries and no others.
    func setAccess(_ access: LibraryAccess, ofMember memberID: String) async throws {
        // The server replaces everything an account may do at once, so the rest has to go back as it was.
        let answer = try await Self.validatedData(for: authenticatedRequest(path: "Users/\(memberID)", query: [:]), with: urlSession)
        guard let user = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              var permissions = user["Policy"] as? [String: Any] else { throw JellyfinClientError.decodingFailed }
        switch access {
        case .everything:
            permissions["EnableAllFolders"] = true
            permissions["EnabledFolders"] = [String]()
        case .only(let identifiers):
            let others = try await allFolders().filter { !$0.isChoice }.map(\.id)
            permissions["EnableAllFolders"] = false
            permissions["EnabledFolders"] = identifiers.union(others).sorted()
        }
        let body = try JSONSerialization.data(withJSONObject: permissions)
        try await upload(body, as: "application/json", path: "Users/\(memberID)/Policy", query: [:])
    }

    private func allFolders() async throws -> [SharedLibrary] {
        let folders: SharedLibraries = try await request(path: "Library/MediaFolders", query: [:])
        return folders.items
    }
}
