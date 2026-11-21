import Foundation

public enum LibrarySort: String, Codable, CaseIterable, Identifiable, Sendable {
    case name = "SortName"
    case year = "ProductionYear"
    case rating = "CommunityRating"
    case recent = "DateCreated"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .name:
            return "Name"
        case .year:
            return "Newest"
        case .rating:
            return "Rating"
        case .recent:
            return "Recently Added"
        }
    }

    public var order: String {
        switch self {
        case .name:
            return "Ascending"
        case .year, .rating, .recent:
            return "Descending"
        }
    }
}

public enum WatchFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case any
    case watched
    case unwatched

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .any:
            return "Any"
        case .watched:
            return "Watched"
        case .unwatched:
            return "Not Watched"
        }
    }
}

public struct LibraryFilters: Codable, Equatable, Sendable {
    public var sort: LibrarySort
    public var watch: WatchFilter
    public var favoritesOnly: Bool
    public var genre: String?
    public var studio: String?
    public var year: Int?
    public var collectionsOnly: Bool

    public init(
        sort: LibrarySort = .name,
        watch: WatchFilter = .any,
        favoritesOnly: Bool = false,
        genre: String? = nil,
        studio: String? = nil,
        year: Int? = nil,
        collectionsOnly: Bool = false
    ) {
        self.sort = sort
        self.watch = watch
        self.favoritesOnly = favoritesOnly
        self.genre = genre
        self.studio = studio
        self.year = year
        self.collectionsOnly = collectionsOnly
    }

    public static let defaults = LibraryFilters()

    public var isActive: Bool {
        self != .defaults
    }
}

public struct LibraryFilterOptions: Equatable, Sendable {
    public let genres: [String]
    public let studios: [String]
    public let years: [Int]

    public init(genres: [String], studios: [String], years: [Int]) {
        self.genres = genres
        self.studios = studios
        self.years = years
    }

    public static let empty = LibraryFilterOptions(genres: [], studios: [], years: [])
}

public final class LibraryFilterStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load(for libraryID: String) -> LibraryFilters {
        guard let data = defaults.data(forKey: key(for: libraryID)),
              let filters = try? JSONDecoder().decode(LibraryFilters.self, from: data) else {
            return .defaults
        }
        return filters
    }

    public func save(_ filters: LibraryFilters, for libraryID: String) {
        guard let data = try? JSONEncoder().encode(filters) else { return }
        defaults.set(data, forKey: key(for: libraryID))
    }

    public func clear(for libraryID: String) {
        defaults.removeObject(forKey: key(for: libraryID))
    }

    private func key(for libraryID: String) -> String {
        "easyfin.libraryFilters.\(libraryID)"
    }
}
