import Foundation

public struct JellyfinPerson: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String?
    public let role: String?
    public let type: String?
    public let primaryImageTag: String?

    public init(id: String, name: String?, role: String?, type: String?, primaryImageTag: String?) {
        self.id = id
        self.name = name
        self.role = role
        self.type = type
        self.primaryImageTag = primaryImageTag
    }

    public enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case role = "Role"
        case type = "Type"
        case primaryImageTag = "PrimaryImageTag"
    }

    /// The person as an item, so their picture loads like any other.
    public var item: JellyfinItem {
        JellyfinItem(
            id: id, name: name ?? "Unknown", type: "Person", overview: nil, productionYear: nil, runTimeTicks: nil,
            imageTags: primaryImageTag.map { ["Primary": $0] }, backdropImageTags: nil, userData: nil
        )
    }
}

extension JellyfinPerson {
    /// Who they play, or how they helped.
    public var credit: String {
        role.flatMap { $0.isEmpty ? nil : $0 } ?? type ?? ""
    }
}

extension Array where Element == JellyfinPerson {
    /// Everyone once, with all their credits. The server lists someone again for each one.
    public var credits: [JellyfinPerson] {
        var order: [String] = []
        var people: [String: JellyfinPerson] = [:]
        for person in self {
            guard let known = people[person.id] else {
                order.append(person.id)
                people[person.id] = person
                continue
            }
            let credits = [known.credit, person.credit].filter { !$0.isEmpty }
            people[person.id] = JellyfinPerson(
                id: known.id,
                name: known.name,
                role: known.credit == person.credit ? known.credit : credits.joined(separator: ", "),
                type: known.type,
                primaryImageTag: known.primaryImageTag ?? person.primaryImageTag
            )
        }
        return order.compactMap { people[$0] }
    }
}
