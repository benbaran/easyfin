@testable import CinewispCore
import Foundation
import Testing

struct HomeStoreTests {
    private let folder = URL.temporaryDirectory.appending(path: "HomeStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test
    func keepsEachPersonsHomeApart() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HomeStore(directory: folder)
        #expect(store.home(forProfile: "http://home|ana") == nil)
        store.save(home("Movies"), forProfile: "http://home|ana")
        store.save(home("Shows"), forProfile: "http://home|ben")
        #expect(store.home(forProfile: "http://home|ana") == home("Movies"))
        #expect(store.home(forProfile: "http://home|ben") == home("Shows"))
        // Nobody can read from the names whose they are.
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.count == 2)
        #expect(!names.contains { $0.contains("ana") || $0.contains("home") })

        store.removeHome(forProfile: "http://home|ana")
        #expect(store.home(forProfile: "http://home|ana") == nil)
        #expect(store.home(forProfile: "http://home|ben") != nil)
        store.removeAll()
        #expect(store.home(forProfile: "http://home|ben") == nil)
    }

    @Test
    func aHomeFromAnotherVersionIsIgnored() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HomeStore(directory: folder)
        store.save(home("Movies"), forProfile: "ana")
        let name = try #require(FileManager.default.contentsOfDirectory(atPath: folder.path).first)
        try Data(#"{"something":"else"}"#.utf8).write(to: folder.appending(path: name))
        #expect(store.home(forProfile: "ana") == nil)
    }

    private func home(_ name: String) -> SavedHome {
        let library = JellyfinItem(
            id: name, name: name, type: "CollectionFolder", overview: nil, productionYear: nil, runTimeTicks: nil,
            imageTags: nil, backdropImageTags: nil, userData: nil
        )
        return SavedHome(
            libraries: [library], resumeItems: [], nextUpItems: [],
            recentlyAdded: [SavedHome.Row(library: library, items: [library])], recommendedItems: [], featuredCollections: []
        )
    }
}
