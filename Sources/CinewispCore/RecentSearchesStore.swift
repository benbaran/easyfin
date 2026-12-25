import Foundation

/// Remembers what each profile looked for, so nobody has to type it again.
/// Profiles never see each other's searches, and nothing leaves the device.
public final class RecentSearchesStore: @unchecked Sendable {
    static let limit = 5

    private let defaults: UserDefaults
    private let key = "easyfin.recentSearches"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The newest search comes first.
    public func searches(forProfile profileID: String) -> [String] {
        load()[profileID] ?? []
    }

    public func remember(_ search: String, forProfile profileID: String) {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else { return }
        var saved = load()
        let others = (saved[profileID] ?? []).filter { $0.caseInsensitiveCompare(search) != .orderedSame }
        saved[profileID] = Array(([search] + others).prefix(Self.limit))
        save(saved)
    }

    public func removeSearches(forProfile profileID: String) {
        var saved = load()
        saved[profileID] = nil
        save(saved)
    }

    public func removeAll() {
        defaults.removeObject(forKey: key)
    }

    private func load() -> [String: [String]] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return Diagnostics.attempt("Reading recent searches", in: .storage) {
            try JSONDecoder().decode([String: [String]].self, from: data)
        } ?? [:]
    }

    private func save(_ searches: [String: [String]]) {
        guard let data = Diagnostics.attempt("Saving recent searches", in: .storage, {
            try JSONEncoder().encode(searches)
        }) else { return }
        defaults.set(data, forKey: key)
    }
}
