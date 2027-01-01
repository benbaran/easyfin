import CinewispCore
import Observation
import SwiftUI

/// Where someone is in the main window. The sidebar, the menus, and the pages all change it.
@MainActor
@Observable
final class MacNavigation {
    enum Place: Hashable {
        case home, favorites, collections, downloads
        case library(String)
        case playlist(String)
    }

    /// `nil` only for a moment, when someone clicks below the last row of the sidebar.
    var selection: Place? = .home {
        didSet {
            guard selection != oldValue else { return }
            path = NavigationPath()
            query = ""
        }
    }
    var path = NavigationPath()
    /// What's in the search field. Results take the page's place while there's something in it.
    var query = ""
    var isSearching = false
    var isCreatingPlaylist = false
    var isInviting = false
    private(set) var refreshCount = 0

    var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Choosing the current place again goes back to its first page.
    func go(to place: Place) {
        selection = place
        path = NavigationPath()
        query = ""
    }

    func goBack() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    /// The page that's open loads again, and keeps its place.
    func refresh() {
        refreshCount += 1
    }

    func show(_ item: JellyfinItem) {
        go(to: .home)
        path.append(item)
    }
}
