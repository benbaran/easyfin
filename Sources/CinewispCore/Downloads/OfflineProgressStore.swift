import Foundation

/// Where someone stopped while the server couldn't be told. It's sent when the server answers again.
public struct OfflineProgress: Codable, Equatable, Sendable {
    public let itemID: String
    public let userID: String
    public let positionTicks: Int64
    public let isPlayed: Bool
    public let date: Date

    public init(itemID: String, userID: String, positionTicks: Int64, isPlayed: Bool, date: Date = .now) {
        self.itemID = itemID
        self.userID = userID
        self.positionTicks = positionTicks
        self.isPlayed = isPlayed
        self.date = date
    }
}

public final class OfflineProgressStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "easyfin.offlineProgress"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func pending(for userID: String) -> [OfflineProgress] {
        all.filter { $0.userID == userID }
    }

    /// Only the last place matters for each video.
    public func add(_ progress: OfflineProgress) {
        save(all.filter { $0.itemID != progress.itemID || $0.userID != progress.userID } + [progress])
    }

    /// Forgets one that the server has. A later one for the same video stays.
    public func remove(_ progress: OfflineProgress) {
        save(all.filter { $0 != progress })
    }

    private var all: [OfflineProgress] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return Diagnostics.attempt("Reading watched positions", in: .storage) {
            try JSONDecoder().decode([OfflineProgress].self, from: data)
        } ?? []
    }

    private func save(_ progress: [OfflineProgress]) {
        Diagnostics.attempt("Saving watched positions", in: .storage) {
            defaults.set(try JSONEncoder().encode(progress), forKey: key)
        }
    }
}
