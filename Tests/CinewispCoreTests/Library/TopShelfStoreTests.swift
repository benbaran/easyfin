@testable import CinewispCore
import Foundation
import Testing

@Suite
struct TopShelfStoreTests {
    @Test
    func savesAndLoadsTopShelfSnapshot() throws {
        let suite = "TopShelfStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let imageDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: imageDirectory)
        }
        let store = TopShelfStore(defaults: defaults, imageDirectory: imageDirectory)
        let snapshot = TopShelfSnapshot(
            profileID: "profile",
            continueWatching: [
                TopShelfEntry(id: "movie", title: "Movie", subtitle: "12m left", imageFileName: nil)
            ],
            nextUp: []
        )

        store.save(snapshot)
        #expect(store.load() == snapshot)
        store.clear()
        #expect(store.load() == nil)
    }

    @Test
    func loadsExistingSharedTopShelfSnapshot() throws {
        let suite = "TopShelfStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let snapshot = TopShelfSnapshot(
            profileID: "existing-profile",
            continueWatching: [
                TopShelfEntry(id: "movie", title: "Movie", subtitle: "12m left", imageFileName: nil)
            ],
            nextUp: []
        )
        defaults.set(try JSONEncoder().encode(snapshot), forKey: "easyfin.topShelf.snapshot.v1")

        #expect(TopShelfStore(defaults: defaults, imageDirectory: nil).load() == snapshot)
    }

    @Test
    func loadsSnapshotsSavedBeforeRecentlyAddedExisted() throws {
        let suite = "TopShelfStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = #"{"profileID":"ana","continueWatching":[],"nextUp":[]}"#
        defaults.set(Data(saved.utf8), forKey: "easyfin.topShelf.snapshot.v1")

        let snapshot = try #require(TopShelfStore(defaults: defaults, imageDirectory: nil).load())
        #expect(snapshot.profileID == "ana")
        #expect(snapshot.recentlyAdded == nil)
        #expect(snapshot.mostUseful.isEmpty)
    }

    @Test
    func smallSpacesShowWhatWasStartedFirst() {
        func entry(_ id: String) -> TopShelfEntry {
            TopShelfEntry(id: id, title: id, subtitle: nil, imageFileName: nil, progress: 0.5)
        }
        func shown(started: [String], next: [String], new: [String]) -> [String] {
            TopShelfSnapshot(
                profileID: "ana", continueWatching: started.map(entry), nextUp: next.map(entry), recentlyAdded: new.map(entry)
            ).mostUseful.map(\.id)
        }
        #expect(shown(started: ["movie"], next: ["episode"], new: ["new"]) == ["movie", "episode"])
        #expect(shown(started: [], next: ["episode"], new: ["new"]) == ["episode"])
        #expect(shown(started: [], next: [], new: ["new"]) == ["new"])
    }

    @Test
    func deepLinkRoundTripsProfileAndItem() throws {
        let url = try #require(TopShelfDeepLink.playbackURL(
            profileID: "https://home.example|viewer",
            itemID: "Movie / 42"
        ))
        let parsed = try #require(TopShelfDeepLink.parse(url))
        #expect(parsed.profileID == "https://home.example|viewer")
        #expect(parsed.itemID == "Movie / 42")
        #expect(TopShelfDeepLink.parse(URL(string: "easyfin://search")!) == nil)
    }
}
