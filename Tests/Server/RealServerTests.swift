import AVFoundation
@testable import CinewispCore
import Foundation
import Testing

/// Asks a real Jellyfin server what the app asks. `Scripts/test-real-server.sh` starts one with a library made for this.
/// Every other test uses made-up answers, so only these notice when a new version of Jellyfin answers differently.
@Suite(.serialized, .enabled(if: RealServer.address != nil, "Run Scripts/test-real-server.sh"), .timeLimit(.minutes(2)))
struct RealServerTests {
    private let server = RealServer()

    // MARK: Signing in

    @Test
    func theServerIsRecognizedAndRejectsAWrongPassword() async throws {
        let found = try await JellyfinClient.validateServer(at: server.url)
        #expect(!found.id.isEmpty)
        #expect(!found.name.isEmpty)
        await #expect(throws: JellyfinClientError.self) {
            try await JellyfinClient.signIn(serverURL: server.url, username: "ana", password: "wrong", deviceID: "test-wrong")
        }
    }

    @Test
    func signingOutEndsTheSignIn() async throws {
        let client = try await server.signIn(device: "leaving")
        try await client.checkSignIn()
        _ = try await client.accountLanguages()
        try await client.signOut()
        await #expect(throws: JellyfinClientError.self) { try await client.checkSignIn() }
    }

    @Test
    func aCodeSignsInAnotherDevice() async throws {
        let client = try await server.signIn()
        #expect(try await JellyfinClient.isQuickConnectEnabled(at: server.url, deviceID: "tv"))
        let request = try await JellyfinClient.beginQuickConnect(at: server.url, deviceID: "tv")
        #expect(request.code.count == DeviceApproval.codeLength)
        #expect(try await !JellyfinClient.quickConnectIsAuthorized(at: server.url, secret: request.secret, deviceID: "tv"))
        await #expect(throws: DeviceApprovalError.self) { try await client.approveDevice(code: "000000") }
        try await client.approveDevice(code: request.code)
        #expect(try await JellyfinClient.quickConnectIsAuthorized(at: server.url, secret: request.secret, deviceID: "tv"))
        let session = try await JellyfinClient.finishQuickConnect(at: server.url, secret: request.secret, deviceID: "tv")
        #expect(session.userID == client.session.userID)
        try await JellyfinClient(session: session).checkSignIn()
    }

    @Test
    func someoneInvitedJoinsAndCanBeRemoved() async throws {
        let client = try await server.signIn()
        #expect(try await client.canInvite())
        let temporary = Invitation.makeTemporaryPassword()
        let member = try await client.addMember(named: "Robin", password: temporary)
        #expect(try await client.members().first { $0.id == member.id }?.hasJoined == false)
        await #expect(throws: InvitationError.self) { try await client.addMember(named: "robin", password: temporary) }

        let guest = try await server.signIn("Robin", password: temporary, device: "guest")
        #expect(try await !guest.canInvite())
        #expect(try await guest.libraries().count == 3)
        await #expect(throws: ProfileChangeError.self) { try await guest.changePassword(from: "wrong", to: "their-own-choice") }
        try await guest.changePassword(from: temporary, to: "their-own-choice")
        _ = try await server.signIn("Robin", password: "their-own-choice", device: "guest-again")
        #expect(try await client.members().first { $0.id == member.id }?.hasJoined == true)

        try await client.resetPassword(ofMember: member.id, to: temporary)
        _ = try await server.signIn("Robin", password: temporary, device: "guest-reset")
        try await client.removeMember(member.id)
        #expect(try await !client.members().contains { $0.id == member.id })
    }

    @Test
    func aGuestOnlySeesTheChosenLibraries() async throws {
        let client = try await server.signIn()
        let libraries = try await client.sharedLibraries()
        #expect(Set(libraries.map(\.name)) == ["Movies", "Shows", "Music"])
        let movies = try #require(libraries.first { $0.name == "Movies" })
        let member = try await client.addMember(named: "Kit", password: "for-this-test")
        #expect(member.access == .everything)
        try await client.setAccess(.only([movies.id]), ofMember: member.id)
        #expect(try await client.members().first { $0.id == member.id }?.access?.includes(movies) == true)

        let guest = try await server.signIn("Kit", password: "for-this-test", device: "kit")
        #expect(try await guest.libraries().map(\.name) == ["Movies"])
        let shows = ["Series"]
        #expect(try await guest.itemPage(searchTerm: "Harbor Lights", itemTypes: shows).items.isEmpty)
        let show = try #require(try await client.itemPage(searchTerm: "Harbor Lights", itemTypes: shows).items.first)
        await #expect(throws: JellyfinClientError.self) { try await guest.item(id: show.id) }
        // Their own playlists still work.
        let movie = try await server.movie("Open Skies", guest)
        let playlist = try await guest.createPlaylist(name: "Mine", itemIDs: [movie.id])
        #expect(try await guest.playlistItems(playlist).map(\.name) == ["Open Skies"])
        try await guest.deletePlaylist(playlist)

        // A collection can hold titles from several libraries, and only shows a guest theirs.
        let created: [String: String] = try await client.mutation(
            path: "Collections", query: ["name": "Everything Good", "ids": "\(movie.id),\(show.id)"], body: [String: String]()
        )
        let collection = try #require(created["Id"])
        try await client.setAccess(.only([movies.id]), ofMember: member.id)
        // The server lists a new collection after a moment, which is longer on a busy computer.
        for _ in 0..<200 where try await client.itemPage(parentID: collection).items.count < 2 {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(try await client.itemPage(parentID: collection).items.count == 2)
        #expect(try await guest.itemPage(parentID: collection).items.map(\.name) == ["Open Skies"])
        try await client.delete(path: "Items/\(collection)")

        try await client.setAccess(.everything, ofMember: member.id)
        #expect(try await guest.libraries().contains { $0.name == "Shows" })
        try await client.removeMember(member.id)
    }

    @Test
    func aProfileKeepsItsPicture() async throws {
        let client = try await server.signIn()
        let movie = try await server.movie("Open Skies", client)
        let photo = try #require(ProfilePhoto.prepare(try await client.imageData(for: movie)))
        try await client.setProfilePicture(photo)
        #expect(try await !client.profilePictureData().isEmpty)
    }

    // MARK: Browsing

    @Test
    func librariesAndTheirTitlesAreListed() async throws {
        let client = try await server.signIn()
        let libraries = try await client.libraries()
        // Another test makes a collection, which gets a library of its own.
        #expect(Set(libraries.compactMap(\.collectionType)).subtracting(["boxsets"]) == ["movies", "tvshows", "music"])
        let movies = try #require(libraries.first { $0.collectionType == "movies" })
        #expect(try await client.itemPage(parentID: movies.id).items.map(\.name) == ["Open Skies", "Quiet Harbor"])
        #expect(Set(try await client.latestItems(in: movies.id).map(\.name)) == ["Open Skies", "Quiet Harbor"])

        let second = try await client.itemPage(parentID: movies.id, startIndex: 1, limit: 1)
        #expect(second.items.map(\.name) == ["Quiet Harbor"])
        #expect(second.totalRecordCount == 2)

        let options = try await client.filterOptions(parentID: movies.id)
        #expect(options.genres == ["Drama"])
        #expect(options.studios == ["Test Pictures"])
        #expect(options.years.contains(2_020))
        var filters = LibraryFilters.defaults
        filters.genre = "Drama"
        #expect(try await client.itemPage(parentID: movies.id, filters: filters).items.map(\.name) == ["Open Skies"])
        #expect(try await client.genres().contains("Drama"))
        for sort in LibrarySort.allCases {
            filters = .defaults
            filters.sort = sort
            #expect(try await client.itemPage(parentID: movies.id, filters: filters).items.count == 2)
        }
    }

    @Test
    func aTitleHasItsDetailsPeopleAndPicture() async throws {
        let client = try await server.signIn()
        let movie = try await client.item(id: try await server.movie("Open Skies", client).id)
        #expect(movie.overview == "A pilot comes home.")
        #expect(movie.productionYear == 2_020)
        #expect(movie.genres == ["Drama"])
        let person = try #require(movie.people?.first)
        #expect(person.name == "Sam Example")
        #expect(try await client.itemPage(personID: person.id, itemTypes: ["Movie"]).items.map(\.id) == [movie.id])
        #expect(try await !client.imageData(for: movie, maxWidth: 100).isEmpty)
        _ = try await client.similarItems(to: movie.id)
        #expect(await client.extras(for: movie.id).isEmpty)
    }

    @Test
    func searchFindsEveryKindOfTitle() async throws {
        let client = try await server.signIn()
        func found(_ term: String, _ group: SearchGroup) async throws -> [String] {
            try await client.itemPage(searchTerm: term, itemTypes: group.itemTypes).items.map(\.name)
        }
        #expect(try await found("harbor", .movies) == ["Quiet Harbor"])
        #expect(try await found("harbor", .shows) == ["Harbor Lights"])
        #expect(try await found("nothing like this", .movies).isEmpty)
    }

    @Test
    func aShowHasSeasonsAndKnowsWhatComesNext() async throws {
        let client = try await server.signIn()
        let page = try await client.itemPage(searchTerm: "Harbor Lights", itemTypes: ["Series"])
        let show = try #require(page.items.first)
        let seasons = try await client.seasons(for: show.id)
        #expect(seasons.map(\.indexNumber) == [1, 2])
        let first = try #require(try await client.episodeToPlay(in: show, seasons: seasons))
        #expect([first.parentIndexNumber, first.indexNumber] == [1, 1])
        let second = try #require(try await client.nextEpisode(after: first))
        #expect([second.parentIndexNumber, second.indexNumber] == [1, 2])
        let third = try #require(try await client.nextEpisode(after: second))
        #expect([third.parentIndexNumber, third.indexNumber] == [2, 1])
        #expect(try await client.nextEpisode(after: third) == nil)

        #expect(try await client.setPlayed(true, for: first.id).played == true)
        #expect(try await client.nextUpItems().map(\.id) == [second.id])
        #expect(try await client.episodeToPlay(in: show, seasons: seasons)?.id == second.id)
        #expect(try await client.setPlayed(false, for: first.id).played == false)
    }

    /// The saved details of titles that nobody opened have to say which show and season an episode belongs to.
    @Test
    func savedTitlesCanBeFoundAndOpenedLater() async throws {
        let answers = SavedAnswers(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        let client = JellyfinClient(session: try await server.signIn().session, urlSession: .shared, savedAnswers: answers)
        for library in try await client.libraries() where library.collectionType != "music" {
            for details in TitleDetails.allCases {
                #expect(try await client.save(details, ofLibrary: library.id, startIndex: 0, noOlderThan: 60) == nil)
            }
        }
        let saved = client.recalling
        let film = try #require(try await saved.itemPage(searchTerm: "open", itemTypes: SearchGroup.movies.itemTypes).items.first)
        #expect(try await saved.item(id: film.id).people?.map(\.name) == ["Sam Example"])
        let show = try #require(try await saved.itemPage(searchTerm: "harbor", itemTypes: SearchGroup.shows.itemTypes).items.first)
        let seasons = try await saved.seasons(for: show.id)
        #expect(seasons.map(\.indexNumber) == [1, 2])
        #expect(try await saved.itemPage(parentID: seasons[0].id).items.map(\.indexNumber) == [1, 2])
        #expect(try await saved.episodeToPlay(in: show, seasons: seasons) != nil)
        await answers.removeAll()
    }

    @Test
    func musicIsListedByArtistAlbumAndSong() async throws {
        let client = try await server.signIn()
        let artist = try #require(try await client.musicArtistPage().items.first)
        #expect(artist.name == "The Testers")
        let album = try #require(try await client.musicAlbumPage(artistID: artist.id).items.first)
        #expect(album.name == "First Album")
        let songs = try await client.musicSongPage(albumID: album.id).items
        #expect(songs.map(\.name) == ["Song 1", "Song 2", "Song 3"])
        #expect(try await client.musicSongPage(limit: 1, isRandom: true).items.count == 1)
        #expect(try await client.lyrics(of: try #require(songs.first).id)?.lines.map(\.start) == [1, 3.5])
        #expect(try await client.lyrics(of: try #require(songs.last).id) == nil)
        for item in [album, try #require(songs.first)] {
            #expect(try await client.similarSongs(to: item).count == 3)
        }
        let plan = try await client.playbackPlan(for: try #require(songs.first))
        #expect(try await server.canPlay(plan, client))
    }

    // MARK: Lists

    @Test
    func favoritesAndPlaylistsChange() async throws {
        let client = try await server.signIn()
        let sky = try await server.movie("Open Skies", client), harbor = try await server.movie("Quiet Harbor", client)
        #expect(try await client.setFavorite(true, for: sky.id).isFavorite == true)
        var filters = LibraryFilters.defaults
        filters.favoritesOnly = true
        #expect(try await client.itemPage(filters: filters).items.map(\.id) == [sky.id])
        #expect(try await client.setFavorite(false, for: sky.id).isFavorite == false)

        let list = try await client.createPlaylist(name: "Weekend", itemIDs: [sky.id])
        try await client.add([harbor.id], toPlaylist: list)
        var entries = try await client.playlistItems(list)
        #expect(entries.map(\.id) == [sky.id, harbor.id])
        try await client.movePlaylistEntry(try #require(entries.last?.playlistItemID), in: list, to: 0)
        entries = try await client.playlistItems(list)
        #expect(entries.map(\.id) == [harbor.id, sky.id])
        try await client.remove([try #require(entries.first?.playlistItemID)], fromPlaylist: list)
        #expect(try await client.playlistItems(list).map(\.id) == [sky.id])
        try await client.renamePlaylist(list, name: "Sunday")
        #expect(try await client.playlists().first { $0.id == list }?.name == "Sunday")
        try await client.deletePlaylist(list)
        #expect(try await !client.playlists().contains { $0.id == list })
    }

    // MARK: Watching

    @Test(arguments: ["Quiet Harbor", "Open Skies"])
    func aVideoPlaysAndItsPlaceIsKept(name: String) async throws {
        let client = try await server.signIn()
        let movie = try await client.item(id: try await server.movie(name, client).id)
        let plan = try await client.playbackPlan(for: movie)
        // Apple's player can't open the second one's file, so the server has to convert or repackage it.
        #expect((plan.playMethod == "DirectPlay") == (name == "Quiet Harbor"))
        #expect(try await server.canPlay(plan, client))

        let place: Int64 = 20 * 10_000_000
        try await client.reportPlaybackStarted(plan)
        try await client.reportPlaybackProgress(plan, positionTicks: place / 2, isPaused: false)
        try await client.reportPlaybackStopped(plan, positionTicks: place)
        #expect(try await client.position(of: movie.id) == place)
        #expect(try await client.resumeItems().map(\.id) == [movie.id])

        let resumed = try await client.playbackPlan(for: movie, startTimeTicks: place)
        #expect(resumed.startTimeTicks == place)
        #expect(try await server.canPlay(resumed, client))
        try await client.reportPlaybackStopped(resumed, positionTicks: place)
        #expect(try await client.forgetPosition(of: movie.id).playbackPositionTicks == 0)
        #expect(try await client.resumeItems().isEmpty)
    }

    /// The server counts such a title as watched after its first file.
    @Test
    func aTitleInTwoFilesGoesOnUntilTheLastOneEnds() async throws {
        let client = try await server.signIn()
        let show = try #require(try await client.itemPage(searchTerm: "Harbor Lights", itemTypes: ["Series"]).items.first)
        let season = try #require(try await client.seasons(for: show.id).first { $0.indexNumber == 1 })
        let episode = try #require(try await client.itemPage(parentID: season.id).items.first { $0.indexNumber == 2 })
        #expect(episode.partCount == 2)
        let parts = try await client.parts(of: episode)
        #expect(parts.map(\.part?.number) == [1, 2])
        #expect(JellyfinItem.partToPlay(in: parts) == 0)
        #expect(try await client.length(of: episode) > (episode.runTimeTicks ?? 0) * 3 / 2)

        func watch(_ part: JellyfinItem, until ticks: Int64) async throws {
            let plan = try await client.playbackPlan(for: part)
            #expect(try await server.canPlay(plan, client))
            try await client.reportPlaybackStarted(plan)
            try await client.reportPlaybackStopped(plan, positionTicks: ticks)
            try await client.settle(part, stoppedAt: ticks)
        }
        let end = try #require(episode.runTimeTicks)
        try await watch(parts[0], until: end)
        #expect(try await client.resumeItems().map(\.id) == [episode.id])
        #expect(try await client.userData(of: episode.id).played == false)
        #expect(JellyfinItem.partToPlay(in: try await client.parts(of: episode)) == 1)

        try await watch(parts[1], until: end / 2)
        #expect(try await client.resumeItems().map(\.id) == [episode.id])
        #expect(JellyfinItem.partToPlay(in: try await client.parts(of: episode)) == 1)
        #expect(try await client.position(of: parts[1].id) == end / 2)

        try await watch(parts[1], until: end)
        #expect(try await client.userData(of: episode.id).played == true)
        #expect(try await client.resumeItems().isEmpty)
        #expect(JellyfinItem.partToPlay(in: try await client.parts(of: episode)) == 0)

        _ = try await client.setPlayed(false, forAllOf: episode)
        #expect(try await client.userData(of: episode.id).played == false)
        #expect(try await client.userData(of: parts[1].id).played == false)
    }

    @Test
    func languagesAndSubtitlesCanBeChosen() async throws {
        let client = try await server.signIn()
        let movie = try await client.item(id: try await server.movie("Open Skies", client).id)
        let tracks = try await client.tracks(of: movie.id)
        #expect(tracks.audio.compactMap(\.language) == ["eng", "fra"])
        let subtitles = try #require(tracks.subtitles.first)
        #expect(subtitles.language == "eng")
        let plan = try await client.playbackPlan(
            for: movie, audioStreamIndex: tracks.audio.last?.index, subtitleStreamIndex: subtitles.index, maxBitrate: 1_500_000
        )
        #expect(try await server.canPlay(plan, client))
        let source = try #require(plan.mediaSourceID)
        let words = try await client.subtitleData(itemID: movie.id, mediaSourceID: source, index: subtitles.index)
        #expect(String(bytes: words, encoding: .utf8)?.contains("Hello from the harbor.") == true)
        _ = try await client.playbackContext(for: movie.id)
    }

    /// Otherwise the server would have to start over whenever someone turns subtitles on or picks another language.
    @Test
    func aVideoHoldsEveryLanguageInTheOrderOfTheServer() async throws {
        let client = try await server.signIn()
        let streamed = try await client.item(id: try await server.movie("Open Skies", client).id)
        let stream = try await client.playbackPlan(for: streamed, subtitleStreamIndex: -1)
        #expect(stream.holdsTextSubtitles)
        #expect(stream.subtitleTracks.map(\.language) == ["eng", "spa", "eng"])
        #expect(try await server.languages(.legible, in: stream, client) == ["en", "es", "en"])
        try await client.reportPlaybackStopped(stream, positionTicks: 0)

        let original = try await client.playbackPlan(for: try await server.movie("Quiet Harbor", client))
        #expect(original.isOriginal)
        #expect(original.audioTracks.count == 2)
        #expect(try await server.languages(.audible, in: original, client).count == 2)
        try await client.reportPlaybackStopped(original, positionTicks: 0)
    }

    @Test
    func anOriginalStaysAsItIsWithSubtitlesAndAnotherLanguage() async throws {
        let client = try await server.signIn()
        let show = try #require(try await client.itemPage(searchTerm: "Harbor Lights", itemTypes: ["Series"]).items.first)
        let season = try #require(try await client.seasons(for: show.id).last)
        let episode = try #require(try await client.itemPage(parentID: season.id).items.first)
        let tracks = try await client.tracks(of: episode.id)
        let french = try #require(tracks.audio.first { $0.language == "fra" })
        let spanish = try #require(tracks.subtitles.first { $0.language == "spa" })
        let plan = try await client.playbackPlan(
            for: episode, audioStreamIndex: french.index, subtitleStreamIndex: spanish.index, mediaSourceID: episode.id,
            choosesOriginalTracks: true
        )
        #expect(plan.isOriginal)
        #expect(plan.needsSoundChoice)
        #expect(try await server.canPlay(plan, client))
        #expect(try await server.languages(.audible, in: plan, client) == ["en", "fr"])
        #expect(try await server.languages(.legible, in: plan, client) == ["en", "es"])

        // A TV gets a stream with both, and so does a stream that's opened ahead of time.
        let stream = try await client.playbackPlan(
            for: episode, audioStreamIndex: french.index, subtitleStreamIndex: spanish.index, mediaSourceID: episode.id
        )
        #expect(!stream.isOriginal)
        #expect(try await server.canPlay(stream, client))
        try await client.keepReady(stream)
        try await client.discard(stream)
    }

    @Test
    func aVideoCanBeDownloaded() async throws {
        let client = try await server.signIn()
        #expect(try await client.canDownload())
        let movie = try await client.item(id: try await server.movie("Quiet Harbor", client).id)
        let plan = try await client.downloadPlan(for: movie, wishes: DownloadWishes(maxBitrate: VideoQuality.unlimitedBitrate))
        let (file, response) = try await URLSession.shared.download(for: plan.request)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init)
        #expect(size == plan.expectedBytes)
    }

    @Test
    func aConvertedDownloadHasTheChosenLanguage() async throws {
        let client = try await server.signIn()
        let movie = try await client.item(id: try await server.movie("Open Skies", client).id)
        var wishes = DownloadWishes(maxBitrate: 400_000)
        #expect(try await client.downloadLanguages(for: movie, wishes: wishes).map(\.code) == ["eng", "fra"])
        wishes.languages = PlaybackLanguages(audio: "fra")
        #expect(try await client.downloadLanguages(for: movie, wishes: wishes).map(\.code) == ["fra", "eng"])
        let plan = try await client.downloadPlan(for: movie, wishes: wishes)
        let pieces = try #require(plan.pieces)
        let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        for index in try store.begin(pieces, attempt: "first", for: "film") {
            var request = plan.request
            request.url = pieces.addresses[index]
            _ = try store.keepPiece(try await URLSession.shared.download(for: request).0, index: index, attempt: "first", for: "film")
        }
        // The server doesn't label the sound, but each language of this film is a tone of its own.
        let pitch = try await server.pitch(of: store.videoURL(for: "film"))
        #expect((650...670).contains(pitch))
    }

    /// The server starts converting again after each pause, and Apple's player must not notice where.
    @Test(arguments: [VideoQuality.unlimitedBitrate, 400_000])
    func aConvertedVideoGoesOnAfterPauses(bitrate: Int) async throws {
        let client = try await server.signIn()
        let movie = try await client.item(id: try await server.movie("Open Skies", client).id)
        let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        var received: DownloadStore.PiecesReceived?
        for attempt in ["first", "second", "third"] {
            let plan = try await client.downloadPlan(for: movie, wishes: DownloadWishes(maxBitrate: bitrate))
            let pieces = try #require(plan.pieces)
            let missing = try store.begin(pieces, attempt: attempt, for: "film")
            #expect(attempt == "first" || missing.count < pieces.addresses.count)
            for index in attempt == "third" ? missing[...] : missing.prefix(pieces.addresses.count / 3) {
                var request = plan.request
                request.url = pieces.addresses[index]
                let (file, response) = try await URLSession.shared.download(for: request)
                #expect((response as? HTTPURLResponse)?.statusCode == 200)
                received = try store.keepPiece(file, index: index, attempt: attempt, for: "film")
            }
        }
        #expect(received?.isComplete == true)
        let pictures = try await server.pictures(in: store.videoURL(for: "film"))
        // 40 seconds of 24 pictures. Converting can lose one at each pause.
        #expect((955...962).contains(pictures))
    }
}

private struct RealServer {
    static let address = ProcessInfo.processInfo.environment["CINEWISP_TEST_SERVER"].flatMap(URL.init(string:))
    private static let password = ProcessInfo.processInfo.environment["CINEWISP_TEST_PASSWORD"] ?? ""

    // The tests only run when there's an address.
    var url: URL { Self.address ?? URL(filePath: "/") }

    func signIn(_ name: String = "ana", password: String? = nil, device: String = "test") async throws -> JellyfinClient {
        let session = try await JellyfinClient.signIn(
            serverURL: url, username: name, password: password ?? Self.password, deviceID: device
        )
        return JellyfinClient(session: session, urlSession: JellyfinClient.apiURLSession)
    }

    func movie(_ name: String, _ client: JellyfinClient) async throws -> JellyfinItem {
        try #require(try await client.itemPage(searchTerm: name, itemTypes: ["Movie"]).items.first)
    }

    /// What Apple's own player can choose from.
    func languages(
        _ kind: AVMediaCharacteristic, in plan: PlaybackPlan, _ client: JellyfinClient
    ) async throws -> [String?] {
        let asset = AVURLAsset(url: plan.url, options: ["AVURLAssetHTTPHeaderFieldsKey": client.mediaRequestHeaders])
        let group = try await asset.loadMediaSelectionGroup(for: kind)
        // The player adds an option for only the foreign parts of each language in a file.
        let options = (group?.options ?? []).filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
        return options.map { $0.locale?.language.languageCode?.identifier(.alpha2) }
    }

    /// How high the sound of a video is, in waves per second.
    func pitch(of file: URL) async throws -> Double {
        let asset = AVURLAsset(url: file)
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVNumberOfChannelsKey: 1, AVSampleRateKey: 48_000
        ])
        reader.add(output)
        reader.startReading()
        var samples: [Int16] = []
        while let data = try output.copyNextSampleBuffer()?.dataBuffer?.dataBytes() {
            samples += data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        }
        let waves = zip(samples, samples.dropFirst()).count { $0 < 0 && $1 >= 0 }
        return Double(waves) / (Double(samples.count) / 48_000)
    }

    /// How many pictures Apple's own player finds in a file, in the order they follow each other.
    func pictures(in file: URL) async throws -> Int {
        let asset = AVURLAsset(url: file)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ])
        reader.add(output)
        reader.startReading()
        var count = 0
        while output.copyNextSampleBuffer() != nil { count += 1 }
        if let error = reader.error { throw error }
        return count
    }

    /// Whether Apple's own player gets a picture or sound out of what the server sends.
    @MainActor
    func canPlay(_ plan: PlaybackPlan, _ client: JellyfinClient) async throws -> Bool {
        let asset = AVURLAsset(url: plan.url, options: ["AVURLAssetHTTPHeaderFieldsKey": client.mediaRequestHeaders])
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.play()
        defer { player.replaceCurrentItem(with: nil) }
        for _ in 0..<300 {
            if item.status == .failed { throw item.error ?? CocoaError(.fileReadUnknown) }
            if player.timeControlStatus == .playing, item.currentTime().seconds > 0.2 { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}
