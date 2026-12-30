@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test
    func seasonsWithoutAPosterUseTheirShows() throws {
        func season(_ more: String) throws -> JellyfinItem {
            try JSONDecoder().decode(JellyfinItem.self, from: Data("""
            {"Id":"season-id","Name":"Season 1","Type":"Season","SeriesId":"series-id"\(more)}
            """.utf8))
        }
        let withoutPoster = try season(#","SeriesPrimaryImageTag":"poster""#)
        #expect(withoutPoster.artworkSource.id == "series-id")
        #expect(withoutPoster.artworkSource.imageTags == ["Primary": "poster"])
        let withPoster = try season(#","SeriesPrimaryImageTag":"poster","ImageTags":{"Primary":"own"}"#)
        #expect(withPoster.artworkSource == withPoster)
        let withNeither = try season("")
        #expect(withNeither.artworkSource == withNeither)
    }

    @Test(arguments: [("movies", "film"), ("tvshows", "tv"), ("music", "music.note"), ("homevideos", "rectangle.stack")])
    func librariesWithoutAPictureShowWhatIsInThem(collectionType: String, symbol: String) throws {
        let library = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"library-id","Name":"Library","Type":"CollectionFolder","CollectionType":"\(collectionType)"}
        """.utf8))
        #expect(library.placeholderSymbol == symbol)
    }

    @Test
    func songsUseTheirAlbumCover() async throws {
        let song = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"song-id","Name":"First Light","Type":"Audio","AlbumId":"album-id","AlbumPrimaryImageTag":"cover"}
        """.utf8))
        #expect(song.artworkSource.imageTags == ["Primary": "cover"])
        URLProtocolStub.handler = { request in
            #expect(request.url?.path.hasSuffix("/Items/album-id/Images/Primary") == true)
            return response(to: request, json: "cover")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(String(bytes: try await client.artworkData(for: song), encoding: .utf8) == "cover")

        let songWithItsOwnPicture = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"song-id","Name":"First Light","Type":"Audio","AlbumId":"album-id","ImageTags":{"Primary":"own"}}
        """.utf8))
        #expect(songWithItsOwnPicture.artworkSource == songWithItsOwnPicture)
        #expect(playbackItem().artworkSource == playbackItem())
    }

    @Test
    func wideArtworkFallsBackToTheMainPicture() async throws {
        URLProtocolStub.handler = { request in
            let isBackdrop = request.url?.path.hasSuffix("/Images/Backdrop") == true
            return response(to: request, status: isBackdrop ? 404 : 200, json: "main picture")
        }
        defer { URLProtocolStub.handler = nil }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let data = try await client.artworkData(for: playbackItem(), type: "Backdrop")
        #expect(String(bytes: data, encoding: .utf8) == "main picture")

        URLProtocolStub.handler = { response(to: $0, status: 404) }
        await #expect(throws: JellyfinClientError.requestFailed(404)) {
            try await client.artworkData(for: playbackItem(), type: "Backdrop")
        }
    }

    @Test
    func wideCardsPreferPicturesThatIncludeTheTitle() async throws {
        URLProtocolStub.handler = { response(to: $0, json: $0.url?.path ?? "") }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        func path(_ details: String) async throws -> String? {
            let item = try JSONDecoder().decode(
                JellyfinItem.self,
                from: Data(#"{"Id":"id","Name":"Name","Type":"Episode",\#(details)}"#.utf8)
            )
            return String(bytes: try await client.artworkData(for: item, type: "Wide"), encoding: .utf8)
        }

        let ownPicture = try await path(#""ImageTags":{"Thumb":"a","Primary":"b"},"BackdropImageTags":["c"]"#)
        #expect(ownPicture?.hasSuffix("/Items/id/Images/Thumb") == true)
        let showPicture = try await path(#""ImageTags":{"Primary":"b"},"ParentThumbItemId":"show","ParentThumbImageTag":"d""#)
        #expect(showPicture?.hasSuffix("/Items/show/Images/Thumb") == true)
        let scene = try await path(#""ImageTags":{"Primary":"b"},"BackdropImageTags":["c"]"#)
        #expect(scene?.hasSuffix("/Items/id/Images/Backdrop") == true)
        let mainPicture = try await path(#""ImageTags":{"Primary":"b"},"BackdropImageTags":[]"#)
        #expect(mainPicture?.hasSuffix("/Items/id/Images/Primary") == true)
    }

    @Test
    func episodesBorrowTheirShowsSceneAndLogo() async throws {
        URLProtocolStub.handler = { response(to: $0, json: $0.url?.path ?? "") }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        func item(_ details: String) throws -> JellyfinItem {
            try JSONDecoder().decode(
                JellyfinItem.self,
                from: Data(#"{"Id":"id","Name":"Name","Type":"Episode",\#(details)}"#.utf8)
            )
        }
        func path(_ data: Data?) -> String { data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "" }

        let episode = try item(
            #""ImageTags":{"Primary":"a"},"ParentBackdropItemId":"show","ParentBackdropImageTags":["b"],"#
                + #""ParentLogoItemId":"show","ParentLogoImageTag":"c""#
        )
        #expect(path(try await client.artworkData(for: episode, type: "Backdrop")).hasSuffix("/Items/show/Images/Backdrop"))
        #expect(path(try await client.logoData(for: episode)).hasSuffix("/Items/show/Images/Logo"))
        let movie = try item(#""ImageTags":{"Logo":"a","Thumb":"b"},"BackdropImageTags":["c"]"#)
        #expect(path(try await client.artworkData(for: movie, type: "Backdrop")).hasSuffix("/Items/id/Images/Backdrop"))
        #expect(path(try await client.logoData(for: movie)).hasSuffix("/Items/id/Images/Logo"))
        // The logo of a title without one is its name, so nothing is requested.
        #expect(try await client.logoData(for: playbackItem()) == nil)
    }

    @Test
    func loadsAProfilesPicture() async throws {
        URLProtocolStub.handler = { request in
            #expect(request.url?.path == "/UserImage")
            #expect(request.url?.query()?.contains("userId=") == true)
            // Another profile's server may not be the one that answers here.
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return response(to: request, json: "picture")
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.profilePictureData() == Data("picture".utf8))
    }

    @Test
    func newEpisodesUseTheirShowsPoster() throws {
        let episode = try JSONDecoder().decode(JellyfinItem.self, from: Data("""
        {"Id":"episode","Name":"Pilot","Type":"Episode","SeriesId":"show","SeriesName":"Show","SeriesPrimaryImageTag":"a"}
        """.utf8))
        #expect(episode.posterSource.id == "show")
        #expect(episode.posterSource.imageTags == ["Primary": "a"])
        #expect(playbackItem().posterSource == playbackItem())
    }

    @Test
    func reusesSavedArtworkUntilTheServerChangesIt() async throws {
        let picture = Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        ) ?? Data()
        URLProtocolStub.handler = { request in
            let (response, _) = response(to: request)
            return (response, picture)
        }
        defer { URLProtocolStub.handler = nil }
        let cache = ArtworkCache(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession(), artworkCache: cache)
        #expect(try await client.imageData(for: item(posterTag: "first")) == picture)

        URLProtocolStub.handler = { response(to: $0, status: 404) }
        #expect(try await client.imageData(for: item(posterTag: "first")) == picture)
        for tag in ["second", nil] {
            await #expect(throws: JellyfinClientError.requestFailed(404)) {
                try await client.imageData(for: item(posterTag: tag))
            }
        }
        await cache.removeAll()
    }

    @Test
    func preparedArtworkIsTheOneThatIsShownLater() async throws {
        let picture = Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        ) ?? Data()
        URLProtocolStub.handler = { (response(to: $0).0, picture) }
        defer { URLProtocolStub.handler = nil }
        let cache = ArtworkCache(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession(), artworkCache: cache)
        let movie = JellyfinItem(
            id: "movie-id", name: "Movie", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: ["Primary": "a", "Logo": "b"], backdropImageTags: ["c"], userData: nil
        )
        for type in ["Primary", "Wide", "Backdrop", "Logo"] {
            try await client.prepareArtwork(for: movie, type: type)
        }

        URLProtocolStub.handler = { response(to: $0, status: 404) }
        for type in ["Primary", "Wide", "Backdrop"] {
            #expect(try await client.artworkData(for: movie, type: type) == picture)
        }
        #expect(try await client.logoData(for: movie, maxWidth: 600) == picture)
        // Nothing could tell whether a picture without a tag is still the right one.
        try await client.prepareArtwork(for: item(posterTag: nil))
        await cache.removeAll()
    }

    func item(posterTag: String?) -> JellyfinItem {
        JellyfinItem(
            id: "movie-id", name: "Movie", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: posterTag.map { ["Primary": $0] }, backdropImageTags: nil, userData: nil
        )
    }

    @Test(arguments: [
        ("Movie", "film"), ("Episode", "tv"), ("Audio", "music.note"), ("BoxSet", "rectangle.stack")
    ])
    func choosesAPlaceholderForMissingArtwork(type: String, symbol: String) {
        let item = JellyfinItem(
            id: "id", name: "Name", type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
        #expect(item.placeholderSymbol == symbol)
    }

    @Test
    func authorizesMediaRequestsWithStandardHeaderOnly() throws {
        let client = JellyfinClient(session: session())

        let headers = client.mediaRequestHeaders

        #expect(Set(headers.keys) == ["Authorization"])
        let authorization = try #require(headers["Authorization"])
        #expect(authorization.hasPrefix("MediaBrowser "))
        #expect(authorization.contains("Client=\"Cinewisp\""))
        #expect(authorization.contains("Token=\"secret token\""))
    }

    @Test
    func buildsAuthenticatedImageURLs() throws {
        let client = JellyfinClient(session: session())
        let movie = JellyfinItem(
            id: "movie",
            name: "Movie",
            type: "Movie",
            overview: nil,
            productionYear: nil,
            runTimeTicks: nil,
            imageTags: nil,
            backdropImageTags: nil,
            userData: nil
        )

        let image = try #require(client.imageURL(for: movie))

        #expect(image.path == "/Items/movie/Images/Primary")
        #expect(image.query()?.contains("maxWidth=600") == true)
        #expect(image.query()?.contains("quality=90") == true)
        #expect(image.query()?.contains("api_key=") == false)

        let request = try #require(client.imageRequest(for: movie))
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
        #expect(request.url?.query()?.contains("api_key=") == false)
    }
}
