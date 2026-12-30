import CinewispCore
import Foundation
import TVServices

@objc(ContentProvider)
final class ContentProvider: TVTopShelfContentProvider {
    private let store = TopShelfStore()

    override func loadTopShelfContent(
        completionHandler: @escaping (TVTopShelfContent?) -> Void
    ) {
        guard let snapshot = store.load() else {
            completionHandler(nil)
            return
        }
        let sections = [
            makeSection(
                title: "Continue Watching",
                entries: snapshot.continueWatching,
                profileID: snapshot.profileID
            ),
            makeSection(
                title: "Next Up",
                entries: snapshot.nextUp,
                profileID: snapshot.profileID
            ),
            makeSection(
                title: "Recently Added",
                entries: snapshot.recentlyAdded ?? [],
                profileID: snapshot.profileID
            )
        ]
        .compactMap { $0 }
        completionHandler(sections.isEmpty ? nil : TVTopShelfSectionedContent(sections: sections))
    }

    private func makeSection(
        title: String,
        entries: [TopShelfEntry],
        profileID: String
    ) -> TVTopShelfItemCollection<TVTopShelfSectionedItem>? {
        let items = entries.prefix(8).compactMap { entry in
            makeItem(entry: entry, profileID: profileID)
        }
        guard !items.isEmpty else { return nil }
        let collection = TVTopShelfItemCollection(items: items)
        collection.title = title
        return collection
    }

    private func makeItem(
        entry: TopShelfEntry,
        profileID: String
    ) -> TVTopShelfSectionedItem? {
        guard let playbackURL = TopShelfDeepLink.playbackURL(
            profileID: profileID,
            itemID: entry.id
        ) else {
            return nil
        }
        let item = TVTopShelfSectionedItem(identifier: "\(profileID)-\(entry.id)")
        item.title = entry.title
        item.imageShape = .hdtv
        item.playAction = TVTopShelfAction(url: playbackURL)
        item.displayAction = TVTopShelfAction(url: playbackURL)
        if let imageURL = store.imageURL(for: entry) {
            item.setImageURL(imageURL, for: [.screenScale1x, .screenScale2x])
        }
        return item
    }
}
