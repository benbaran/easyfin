import CinewispCore
import SwiftUI

struct CinewispItemDestination: View {
    let item: JellyfinItem

    var body: some View {
        if item.isPlaylist {
            PlaylistView(playlist: item)
        } else if item.hasDetails {
            ItemDetailView(item: item)
        } else if item.collectionType == "music" {
            MusicHomeView()
        } else if item.type == "MusicArtist" {
            MusicListView(title: item.name, category: .albums(artistID: item.id))
        } else if item.type == "MusicAlbum" {
            MusicListView(title: item.name, category: .songs(albumID: item.id))
        } else {
            ItemListView(title: item.name, parentID: item.id, isSeason: item.type == "Season")
        }
    }
}

extension EnvironmentValues {
    /// The pages that are open, for menus, where a link can't be used.
    @Entry var navigationPath: Binding<NavigationPath>?
    /// Grows when someone asks to refresh from the Mac's menu.
    @Entry var refreshCount = 0
}

extension View {
    /// Loads a page whenever it appears, and again when someone refreshes it.
    func loadsPage(_ load: @escaping @MainActor () async -> Void) -> some View {
        modifier(PageLoading(load: load))
    }
}

private struct PageLoading: ViewModifier {
    @Environment(\.refreshCount) private var refreshCount
    let load: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content.task(id: refreshCount) { await load() }
    }
}

/// Every page that isn't about one item. Pages open by value everywhere, because a link that holds its page
/// itself keeps the links on that page from opening anything.
enum CinewispPage: Hashable, View {
    case recentlyAdded(title: String, libraryID: String)
    case genre(String)
    case favorites
    case collections
    case artists
    case albums
    case songs
#if !os(tvOS)
    case downloads
#endif

    var body: some View {
        switch self {
        case .recentlyAdded(let title, let libraryID):
            ItemListView(title: title, parentID: libraryID, initialFilters: LibraryFilters(sort: .recent))
        case .genre(let genre):
            ItemListView(title: genre, initialFilters: LibraryFilters(genre: genre))
        case .favorites:
            ItemListView(title: "Favorites", initialFilters: LibraryFilters(favoritesOnly: true))
        case .collections:
            ItemListView(title: "Collections", initialFilters: LibraryFilters(collectionsOnly: true))
        case .artists:
            MusicListView(title: "Artists", category: .artists)
        case .albums:
            MusicListView(title: "Albums", category: .albums(artistID: nil))
        case .songs:
            MusicListView(title: "Songs", category: .songs(albumID: nil))
#if !os(tvOS)
        case .downloads:
            DownloadsView()
#endif
        }
    }
}

extension View {
    func cinewispNavigationDestination() -> some View {
        navigationDestination(for: JellyfinItem.self) { item in
            CinewispItemDestination(item: item)
                // Another title that takes this one's place starts a page of its own.
                .id(item.id)
        }
        .navigationDestination(for: JellyfinPerson.self) { person in
            PersonView(person: person)
        }
        .navigationDestination(for: CinewispPage.self) { $0 }
    }
}
