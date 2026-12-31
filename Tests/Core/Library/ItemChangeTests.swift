@testable import CinewispCore
import Testing

@Suite
struct ItemChangeTests {
    @Test
    func changesOnlyTheMatchingItem() {
        let change = ItemChange(itemID: "two", userData: UserData(playbackPositionTicks: 0, played: true))
        var pages = ItemPages()
        pages.append(ItemsResponse(items: [item("one"), item("two")], totalRecordCount: 2))
        pages.apply(change)
        #expect(pages.items.map { $0.userData?.played } == [nil, true])
        #expect(pages.items[1].name == "two")
    }

    @Test
    func offersOnlyWhatMakesSenseForEachKindOfItem() {
        #expect(item("a", type: "Series").canBeWatched)
        #expect(!item("a", type: "Audio").canBeWatched)
        #expect(item("a", type: "Audio").canBeFavorite)
        for type in ["CollectionFolder", "Playlist", "Person", nil] {
            #expect(!item("a", type: type).canBeFavorite)
        }
        #expect(!item("a").hasProgress)
        #expect(item("a").copy(userData: UserData(playbackPositionTicks: 5, played: false)).hasProgress)
    }

    @Test
    func listsEveryoneOnceWithAllTheirCredits() {
        let people = [
            person("1", role: "Sam", type: "Actor"),
            person("2", role: "", type: "Director"),
            person("2", role: "Writer", type: "Writer", picture: "tag"),
            person("1", role: "Sam", type: "Actor")
        ]
        let credits = people.credits
        #expect(credits.map(\.id) == ["1", "2"])
        #expect(credits.map(\.credit) == ["Sam", "Director, Writer"])
        #expect(credits[1].item.imageTags == ["Primary": "tag"])
        #expect(credits[1].item.placeholderSymbol == "person.fill")
        #expect(person("3", role: nil, type: nil).credit.isEmpty)
    }

    private func item(_ id: String, type: String? = "Movie") -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }

    private func person(_ id: String, role: String?, type: String?, picture: String? = nil) -> JellyfinPerson {
        JellyfinPerson(id: id, name: id, role: role, type: type, primaryImageTag: picture)
    }
}
