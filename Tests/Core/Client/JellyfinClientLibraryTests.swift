@testable import CinewispCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

extension JellyfinClientTests {
    @Test
    func forgetsWherePlaybackStopped() async throws {
        server.reply = { request in
            #expect(request.url?.path == "/UserItems/film/UserData")
            #expect(request.url?.query() == "userId=user-id")
            #expect(request.httpMethod == "POST")
            let body = try #require(request.bodyData())
            // Anything else in the request would change it too, such as whether this is a favorite.
            #expect(try JSONSerialization.jsonObject(with: body) as? [String: Int] == ["PlaybackPositionTicks": 0])
            return response(to: request, json: #"{"PlaybackPositionTicks":0,"Played":false,"IsFavorite":true}"#)
        }
        let result = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).forgetPosition(of: "film")
        #expect(result == UserData(playbackPositionTicks: 0, played: false, isFavorite: true))
    }

    @Test
    func findsEverythingWithAPerson() async throws {
        server.reply = { request in
            let query = request.url?.query() ?? ""
            #expect(request.url?.path == "/Items")
            #expect(query.contains("personIds=person"))
            #expect(query.contains("recursive=true"))
            #expect(query.contains("includeItemTypes=Movie"))
            return response(to: request, json: #"{"Items":[{"Id":"film","Name":"Film"}],"TotalRecordCount":1}"#)
        }
        let page = try await JellyfinClient(session: session(), urlSession: stubbedURLSession()).itemPage(personID: "person", itemTypes: ["Movie"])
        #expect(page.items.map(\.id) == ["film"])
    }

    @Test
    func loadsLibrariesItemsAndDetails() async throws {
        server.reply = { request in
            #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"secret token\"") == true)
            #expect(request.value(forHTTPHeaderField: "X-Emby-Authorization") == nil)
            #expect(request.value(forHTTPHeaderField: "X-MediaBrowser-Token") == nil)

            switch request.url?.path {
            case "/UserViews":
                #expect(request.url?.query()?.contains("userId=user-id") == true)
                return response(to: request, json: itemsJSON)
            case "/Items":
                let query = request.url?.query() ?? ""
                #expect(query.contains("userId=user-id"))
                #expect(query.contains("sortBy=SortName"))
                if query.contains("parentId=library-id") {
                    #expect(query.contains("recursive=false"))
                } else if query.contains("searchTerm=matrix") {
                    #expect(query.contains("searchTerm=matrix"))
                    #expect(query.contains("recursive=true"))
                } else {
                    #expect(query.contains("recursive=false"))
                }
                return response(to: request, json: itemsJSON)
            case "/UserItems/Resume":
                #expect(request.url?.query()?.contains("mediaTypes=Video") == true)
                #expect(request.url?.query()?.contains("enableUserData=true") == true)
                return response(
                    to: request,
                    json: #"""
                        {"Items":[{"Id":"resume-id","Name":"Episode","Type":"Episode","SeriesName":"Show","ParentIndexNumber":2,"IndexNumber":5,\#
                        "RunTimeTicks":3600000000,"UserData":{"PlaybackPositionTicks":600000000,"PlayedPercentage":16.7,\#
                        "Played":false}}],"TotalRecordCount":1}
                        """#
                )
            case "/Shows/NextUp":
                #expect(request.url?.query()?.contains("enableResumable=true") == true)
                #expect(request.url?.query()?.contains("enableRewatching=false") == true)
                return response(
                    to: request,
                    json: #"""
                        {"Items":[{"Id":"next-up-id","Name":"Next Episode","Type":"Episode","SeriesName":"Show","SeriesId":"series-id",\#
                        "ParentIndexNumber":2,"IndexNumber":6,"RunTimeTicks":27000000000,\#
                        "UserData":{"PlaybackPositionTicks":0,"PlayedPercentage":0,"Played":false}}],"TotalRecordCount":1}
                        """#
                )
            case "/Items/movie-id":
                #expect(request.url?.query()?.contains("userId=user-id") == true)
                #expect(request.url?.query()?.contains("People") == true)
                return response(
                    to: request,
                    json: #"{"Id":"movie-id","Name":"Movie","Type":"Movie","RunTimeTicks":7200000000}"#
                )
            default:
                Issue.record("Unexpected request: \(request.url?.absoluteString ?? "")")
                return response(to: request, status: 404)
            }
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.libraries().map(\.id) == ["movie-id"])
        #expect(try await client.itemPage().items.map(\.name) == ["Movie"])
        #expect(try await client.itemPage(parentID: "library-id").items.map(\.name) == ["Movie"])
        #expect(try await client.itemPage(searchTerm: "matrix").items.map(\.name) == ["Movie"])
        let resumeItem = try #require(await client.resumeItems().first)
        #expect(resumeItem.episodeLabel == "Show · S2 E5")
        #expect(resumeItem.nameInSeason == "5. \(resumeItem.name)")
        #expect(resumeItem.remainingDuration == "5m left")
        let nextUpItem = try #require(await client.nextUpItems().first)
        #expect(nextUpItem.episodeLabel == "Show · S2 E6")
        #expect(nextUpItem.duration == "45m")
        #expect(nextUpItem.userData?.played == false)
        let currentEpisode = JellyfinItem(
            id: "current-episode",
            name: "Current Episode",
            type: "Episode",
            overview: nil,
            productionYear: nil,
            seriesName: "Show",
            runTimeTicks: nil,
            imageTags: nil,
            backdropImageTags: nil,
            userData: nil
        )
        #expect(try await client.nextEpisode(after: currentEpisode)?.name == "Next Episode")
        #expect(try await client.item(id: "movie-id").duration == "12m")
    }

    @Test(arguments: [true, false])
    func findsTheEpisodeAfterTheCurrentOne(hasFollowingEpisode: Bool) async throws {
        server.reply = { request in
            #expect(request.url?.path == "/Shows/series-id/Episodes")
            #expect(request.url?.query()?.contains("startItemId=episode-1") == true)
            let following = hasFollowingEpisode ? #",{"Id":"episode-2","Name":"Second","Type":"Episode"}"# : ""
            return response(
                to: request,
                json: #"{"Items":[{"Id":"episode-1","Name":"First","Type":"Episode"}\#(following)],"TotalRecordCount":2}"#
            )
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let current = JellyfinItem(
            id: "episode-1", name: "First", type: "Episode", overview: nil,
            productionYear: nil, seriesID: "series-id", runTimeTicks: nil,
            imageTags: nil, backdropImageTags: nil, userData: nil
        )
        #expect(try await client.nextEpisode(after: current)?.id == (hasFollowingEpisode ? "episode-2" : nil))
    }

    @Test
    func genresFromEveryLibraryOpenMoviesAndShows() async throws {
        server.reply = { request in
            let query = request.url?.query() ?? ""
            #expect(query.contains("includeItemTypes=Movie,Series"))
            if request.url?.path == "/Items" {
                #expect(query.contains("recursive=true"))
                #expect(query.contains("genres=Adventure"))
            }
            return response(to: request, json: #"{"Items":[{"Id":"a","Name":"Adventure"}],"TotalRecordCount":1}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.genres() == ["Adventure"])
        #expect(try await client.itemPage(filters: LibraryFilters(genre: "Adventure")).items.count == 1)
    }

    @Test
    func aShowPlaysTheNextEpisodeOrElseItsFirst() async throws {
        func item(_ id: String, _ type: String, index: Int? = nil) -> JellyfinItem {
            JellyfinItem(
                id: id, name: id, type: type, overview: nil, productionYear: nil, indexNumber: index,
                runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
            )
        }
        let show = item("show", "Series")
        let seasons = [item("specials", "Season", index: 0), item("one", "Season", index: 1)]
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())

        server.reply = { request in
            #expect(request.url?.query()?.contains("seriesId=show") == true)
            return response(to: request, json: #"{"Items":[{"Id":"next","Name":"Next"}],"TotalRecordCount":1}"#)
        }
        #expect(try await client.episodeToPlay(in: show, seasons: seasons)?.id == "next")

        server.reply = { request in
            guard request.url?.path == "/Shows/show/Episodes" else {
                return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
            }
            #expect(request.url?.query()?.contains("seasonId=one") == true)
            return response(to: request, json: #"{"Items":[{"Id":"first","Name":"First"}],"TotalRecordCount":1}"#)
        }
        #expect(try await client.episodeToPlay(in: show, seasons: seasons)?.id == "first")
        #expect(try await client.episodeToPlay(in: show, seasons: []) == nil)
    }

    @Test
    func leavesOutLibrariesTheAppCannotShow() async throws {
        server.reply = { request in
            response(to: request, json: """
            {"Items":[
              {"Id":"movies","Name":"Movies","CollectionType":"movies"},
              {"Id":"tv","Name":"Live TV","CollectionType":"livetv"},
              {"Id":"books","Name":"Books","CollectionType":"books"},
              {"Id":"playlists","Name":"Playlists","CollectionType":"playlists"},
              {"Id":"mixed","Name":"Everything"}
            ],"TotalRecordCount":5}
            """)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.libraries().map(\.id) == ["movies", "mixed"])
    }

    @Test
    func homeSkipsLibrariesWithoutTitlesOfTheirOwn() throws {
        func library(_ kind: String) throws -> JellyfinItem {
            try JSONDecoder().decode(
                JellyfinItem.self,
                from: Data(#"{"Id":"id","Name":"Name","CollectionType":"\#(kind)"}"#.utf8)
            )
        }
        #expect(try library("movies").hasNewTitles)
        #expect(try library("tvshows").hasNewTitles)
        #expect(try !library("boxsets").hasNewTitles)
        #expect(try !library("livetv").hasNewTitles)
        #expect(try library("boxsets").isCollectionsLibrary)
        #expect(try !library("movies").isCollectionsLibrary)
    }

    @Test
    func searchesOneKindOfItemAtATime() async throws {
        server.reply = { request in
            let query = request.url?.query() ?? ""
            #expect(query.contains("searchTerm=light"))
            #expect(query.contains("includeItemTypes=MusicArtist,MusicAlbum,Audio"))
            #expect(query.contains("recursive=true"))
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.itemPage(searchTerm: "light", itemTypes: SearchGroup.music.itemTypes).items.isEmpty)
        let types = SearchGroup.allCases.flatMap(\.itemTypes)
        #expect(Set(types).count == types.count)
        #expect(Set(SearchGroup.allCases.map(\.title)).count == SearchGroup.allCases.count)
    }

    @Test
    func requestsOnePageAtATime() async throws {
        server.reply = { request in
            let query = request.url?.query() ?? ""
            #expect(query.contains("startIndex=100"))
            #expect(query.contains("limit=50"))
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":120}"#)
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.itemPage(startIndex: 100, limit: 50).totalRecordCount == 120)
        #expect(try await client.musicArtistPage(startIndex: 100, limit: 50).totalRecordCount == 120)
        #expect(try await client.musicAlbumPage(startIndex: 100, limit: 50).totalRecordCount == 120)
        #expect(try await client.musicSongPage(startIndex: 100, limit: 50).totalRecordCount == 120)
    }

    @Test
    func updatesUserStateAndLoadsRelatedItems() async throws {
        server.reply = { request in
            switch request.url?.path {
            case "/UserPlayedItems/movie-id":
                #expect(request.httpMethod == "POST")
                return response(
                    to: request,
                    json: #"{"PlaybackPositionTicks":0,"Played":true,"PlayedPercentage":100,"IsFavorite":false}"#
                )
            case "/UserFavoriteItems/movie-id":
                #expect(request.httpMethod == "DELETE")
                return response(
                    to: request,
                    json: #"{"PlaybackPositionTicks":0,"Played":false,"PlayedPercentage":0,"IsFavorite":false}"#
                )
            case "/Items/movie-id/Similar":
                #expect(request.url?.query()?.contains("limit=12") == true)
                return response(to: request, json: itemsJSON)
            case "/Shows/series-id/Seasons":
                #expect(request.url?.query()?.contains("enableUserData=true") == true)
                return response(to: request, json: itemsJSON)
            default:
                return response(to: request, status: 404)
            }
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.setPlayed(true, for: "movie-id").played == true)
        #expect(try await client.setFavorite(false, for: "movie-id").isFavorite == false)
        #expect(try await client.similarItems(to: "movie-id").first?.id == "movie-id")
        #expect(try await client.seasons(for: "series-id").first?.id == "movie-id")
    }

    @Test
    func listsTrailersAndExtrasThatAreWorthWatching() async {
        server.reply = { request in
            switch request.url?.path {
            case "/Items/film/LocalTrailers":
                response(to: request, json: #"[{"Id":"t","Name":"Trailer","Type":"Trailer","ExtraType":"Trailer"}]"#)
            case "/Items/film/SpecialFeatures":
                response(to: request, json: #"""
                    [{"Id":"d","Name":"The Lost Field","Type":"Video","ExtraType":"DeletedScene","RunTimeTicks":400000000,
                    "ImageTags":{"Primary":"p"},"BackdropImageTags":["b"]},
                    {"Id":"s","Name":"Sample","Type":"Video","ExtraType":"Sample"},
                    {"Id":"m","Name":"Theme","Type":"Audio","ExtraType":"ThemeSong"}]
                    """#)
            case "/Items/show/LocalTrailers":
                response(to: request, json: #"[{"Id":"t","Name":"First Look","Type":"Trailer","ExtraType":"Trailer"}]"#)
            default:
                response(to: request, status: 500)
            }
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let extras = await client.extras(for: "film")
        #expect(extras.map(\.id) == ["t", "d"])
        // "Trailer · Trailer" would say the same thing twice.
        #expect(extras.map(\.extraLabel) == [nil, "Deleted Scene"])
        #expect(extras.last?.wideArtwork.type == "Primary")
        #expect(extras.last?.duration == "1m")

        // A problem with one part keeps the other.
        #expect(await client.extras(for: "show").map(\.extraLabel) == ["Trailer"])
        #expect(await client.extras(for: "other").isEmpty)
    }

    @Test
    func appliesLibraryFiltersAndLoadsFilterOptions() async throws {
        server.reply = { request in
            if request.url?.path == "/Items" {
                let query = request.url?.query() ?? ""
                #expect(query.contains("genres=Adventure"))
                #expect(query.contains("studios=Cinewisp%20Studios"))
                #expect(query.contains("years=2025"))
                #expect(query.contains("isFavorite=true"))
                #expect(query.contains("isPlayed=false"))
                #expect(query.contains("sortBy=CommunityRating"))
                #expect(query.contains("sortOrder=Descending"))
                #expect(query.contains("includeItemTypes=BoxSet"))
                return response(to: request, json: itemsJSON)
            }
            return response(
                to: request,
                json: request.url?.path == "/Years"
                    ? #"{"Items":[{"Id":"2025","Name":"2025"}],"TotalRecordCount":1}"#
                    : itemsJSON
            )
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        let filters = LibraryFilters(
            sort: .rating,
            watch: .unwatched,
            favoritesOnly: true,
            genre: "Adventure",
            studio: "Cinewisp Studios",
            year: 2025,
            collectionsOnly: true
        )
        #expect(try await client.itemPage(parentID: "movies", filters: filters).items.first?.id == "movie-id")
        let options = try await client.filterOptions(parentID: "movies")
        #expect(options.genres == ["Movie"])
        #expect(options.studios == ["Movie"])
        #expect(options.years == [2025])
    }

    @Test
    func loadsLatestMediaAndFeaturedCollections() async throws {
        server.reply = { request in
            if request.url?.path == "/Items/Latest" {
                #expect(request.url?.query()?.contains("parentId=library-id") == true)
                return response(
                    to: request,
                    json: #"[{"Id":"latest-id","Name":"Latest Movie","Type":"Movie"}]"#
                )
            }
            #expect(request.url?.query()?.contains("includeItemTypes=BoxSet") == true)
            return response(
                to: request,
                json: #"{"Items":[{"Id":"collection-id","Name":"Favorites","Type":"BoxSet"}],"TotalRecordCount":1}"#
            )
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.latestItems(in: "library-id").first?.id == "latest-id")
        #expect(try await client.featuredCollections().first?.id == "collection-id")
    }

    @Test
    func managesPlaylistsWithJellyfinContracts() async throws {
        server.reply = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/Items"):
                #expect(request.url?.query()?.contains("includeItemTypes=Playlist") == true)
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"playlist","Name":"Favorites","Type":"Playlist"}],"TotalRecordCount":1}"#
                )
            case ("GET", "/Playlists/playlist/Items"):
                #expect(request.url?.query()?.contains("enableUserData=true") == true)
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"movie","PlaylistItemId":"entry","Name":"Movie","Type":"Movie"}],"TotalRecordCount":1}"#
                )
            case ("POST", "/Playlists"):
                let body = try #require(request.bodyData())
                let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
                #expect(payload["Name"] as? String == "Weekend")
                #expect(payload["UserId"] as? String == "user-id")
                #expect(payload["Ids"] as? [String] == ["movie"])
                return response(to: request, json: #"{"Id":"new-playlist"}"#)
            case ("POST", "/Playlists/playlist"):
                let body = try #require(request.bodyData())
                let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
                #expect(payload["Name"] as? String == "Renamed")
                return response(to: request, json: "{}")
            case ("DELETE", "/Items/playlist"):
                return response(to: request, json: "{}")
            case ("POST", "/Playlists/playlist/Items"):
                #expect(request.url?.query()?.contains("ids=movie-2") == true)
                return response(to: request, json: "{}")
            case ("DELETE", "/Playlists/playlist/Items"):
                #expect(request.url?.query()?.contains("entryIds=entry") == true)
                return response(to: request, json: "{}")
            case ("POST", "/Playlists/playlist/Items/entry/Move/0"):
                return response(to: request, json: "{}")
            default:
                Issue.record("Unexpected request: \(request.httpMethod ?? "") \(request.url?.path ?? "")")
                return response(to: request, status: 500)
            }
        }

        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.playlists().first?.id == "playlist")
        let items = try await client.playlistItems("playlist")
        #expect(items.first?.playlistItemID == "entry")
        #expect(items.first?.copy(name: "Renamed").name == "Renamed")
        #expect(items.first?.copy(name: "Renamed").copy(name: items.first?.name) == items.first)
        #expect(try await client.createPlaylist(name: "Weekend", itemIDs: ["movie"]) == "new-playlist")
        try await client.renamePlaylist("playlist", name: "Renamed")
        try await client.deletePlaylist("playlist")
        try await client.add(["movie-2"], toPlaylist: "playlist")
        try await client.remove(["entry"], fromPlaylist: "playlist")
        try await client.movePlaylistEntry("entry", in: "playlist", to: 0)
    }

    @Test
    func browsesMusicWithArtistAndAlbumScopes() async throws {
        server.reply = { request in
            let url = try #require(request.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map {
                ($0.name, $0.value ?? "")
            })
            #expect(query["userId"] == "user-id")
            switch url.path {
            case "/Artists":
                #expect(query["sortBy"] == "SortName")
                return response(to: request, json: #"{"Items":[{"Id":"artist","Name":"Artist","Type":"MusicArtist"}],"TotalRecordCount":1}"#)
            case "/Items":
                if query["includeItemTypes"] == "MusicAlbum" {
                    #expect(query["artistIds"] == "artist")
                    #expect(query["recursive"] == "true")
                    return response(to: request, json: #"{"Items":[{"Id":"album","Name":"Album","Type":"MusicAlbum"}],"TotalRecordCount":1}"#)
                }
                #expect(query["includeItemTypes"] == "Audio")
                #expect(query["parentId"] == "album")
                #expect(query["sortBy"] == "ParentIndexNumber,IndexNumber,SortName")
                return response(
                    to: request,
                    json: #"{"Items":[{"Id":"song","Name":"Song","Type":"Audio","Artists":["Artist"],"Album":"Album"}],"TotalRecordCount":1}"#
                )
            default:
                Issue.record("Unexpected music request path")
                return response(to: request, status: 404)
            }
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.musicArtistPage().items.first?.name == "Artist")
        #expect(try await client.musicAlbumPage(artistID: "artist").items.first?.name == "Album")
        let song = try #require(await client.musicSongPage(albumID: "album").items.first)
        #expect(song.artists == ["Artist"])
        #expect(song.album == "Album")
    }

    @Test
    func browsesAllMusicAndHandlesEmptyLibraries() async throws {
        server.reply = { request in
            let url = try #require(request.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map {
                ($0.name, $0.value ?? "")
            })
            #expect(url.path == "/Items")
            #expect(query["parentId"] == nil)
            #expect(query["artistIds"] == nil)
            #expect(["MusicAlbum", "Audio"].contains(query["includeItemTypes"] ?? ""))
            #expect(query["sortBy"] == "SortName")
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.musicAlbumPage().items.isEmpty)
        #expect(try await client.musicSongPage().items.isEmpty)
    }

    @Test
    func thePlusInANameReachesTheServer() async throws {
        server.reply = { [self] request in
            #expect(request.url?.absoluteString.contains("studios=Disney%2B") == true)
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        _ = try await client.itemPage(filters: LibraryFilters(studio: "Disney+"), startIndex: 0)
        #expect(server.requestedPaths == ["/Items"])
    }

    @Test
    func asksWhereSomeoneStoppedAndForRandomSongs() async throws {
        server.reply = { [self] request in
            if request.url?.path == "/UserItems/film/UserData" {
                return response(to: request, json: #"{"PlaybackPositionTicks":900}"#)
            }
            #expect(request.url?.absoluteString.contains("sortBy=Random") == true)
            return response(to: request, json: #"{"Items":[],"TotalRecordCount":0}"#)
        }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.position(of: "film") == 900)
        _ = try await client.musicSongPage(limit: 1, isRandom: true)
        #expect(server.requestedPaths == ["/UserItems/film/UserData", "/Items"])
    }
}
