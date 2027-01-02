@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct DownloadsModelTests {
    private let defaults = MemoryDefaults()
    private let store = DownloadStore(root: .temporaryDirectory.appending(path: UUID().uuidString))
    private let credentials = MemoryCredentials()

    @Test
    func aSeasonArrivesInOrderAndPlaysWithoutTheServer() async throws {
        let server = library()
        let downloads = try makeDownloads(server)
        await downloads.addSeason(JellyfinItem(
            id: "season", name: "Season 1", type: "Season", overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        ))
        #expect(downloads.visible.map(\.item.id) == ["one", "two"])
        #expect(await eventually { downloads.finished.count == 2 })
        #expect(downloads.errorMessage == nil)
        #expect(downloads.size(of: downloads.visible) == 10)

        let video = try #require(downloads.video(for: Self.episode("one", 1)))
        #expect(try Data(contentsOf: video.url) == Data("video".utf8))
        #expect(video.subtitles.map(\.index) == [2])
        #expect(await downloads.subtitles(for: Self.episode("one", 1), index: 2)?.text(at: 1.5) == "Hello")
        #expect(downloads.nextEpisode(after: Self.episode("one", 1))?.id == "two")
        #expect(downloads.nextEpisode(after: Self.episode("two", 2)) == nil)

        // Choosing it again changes nothing, and it's still here after the app closes.
        await downloads.add([Self.episode("one", 1)])
        #expect(downloads.visible.count == 2)
        #expect(try makeDownloads(server).finished.map(\.item.id) == ["one", "two"])
    }

    @Test
    func everyFileOfATitleArrivesAndPlaysWithoutTheServer() async throws {
        let working = library(), isAway = Switch()
        let server = StubServer { request in
            if isAway.isOn { return .init(failure: URLError(.notConnectedToInternet)) }
            switch request.url?.path {
            case "/Items/film":
                return .init(json: #"{"Id":"film","Name":"Film","Type":"Movie","RunTimeTicks":36000000000,"PartCount":2}"#)
            case "/Videos/film/AdditionalParts":
                return .init(json: #"{"Items":[{"Id":"rest","Name":"File","Type":"Video","RunTimeTicks":36000000000}],"TotalRecordCount":1}"#)
            default:
                return try working.reply(request)
            }
        }
        let film = JellyfinItem(
            id: "film", name: "Film", type: "Movie", overview: nil, productionYear: nil,
            runTimeTicks: 36_000_000_000, imageTags: nil, backdropImageTags: nil, userData: nil, partCount: 2
        )
        let account = try makeAccount(server)
        let downloads = makeDownloads(server, account: account)
        await downloads.add([film])
        #expect(downloads.visible.map(\.item.name) == ["Film · Part 1", "Film · Part 2"])
        #expect(await eventually { downloads.download(of: film)?.state == .finished })

        isAway.isOn = true
        let controller = PlaybackController(
            client: try #require(account.client), item: film,
            preferencesStore: PlaybackPreferencesStore(defaults: defaults), copyStore: VideoCopyStore(defaults: defaults),
            localVideos: downloads, handleFailure: { UserFacingError.message(for: $0) }
        )
        await controller.prepare()
        #expect(controller.errorMessage == nil)
        #expect(controller.parts.map(\.id) == ["film", "rest"])
        await controller.playPart(controller.parts[1])
        #expect(controller.isLocal)
        #expect(controller.item.id == "rest")
        controller.stop()

        downloads.remove(try #require(downloads.download(of: film)).records)
        #expect(downloads.visible.isEmpty)
    }

    @Test
    func removingWatchedDownloadsMakesRoomAndKeepsTheRest() async throws {
        let downloads = try makeDownloads(library())
        await downloads.add([Self.episode("one", 1), Self.episode("two", 2)])
        #expect(await eventually { downloads.finished.count == 2 })
        let file = try #require(downloads.video(for: Self.episode("one", 1))).url

        downloads.apply(ItemChange(itemID: "one", userData: UserData(playbackPositionTicks: 0, played: true)))
        #expect(downloads.watched.map(\.item.id) == ["one"])
        downloads.remove(downloads.watched)
        #expect(downloads.visible.map(\.item.id) == ["two"])
        #expect(!FileManager.default.fileExists(atPath: file.path))

        downloads.removeAll(exceptFor: ["someone else"])
        #expect(downloads.visible.isEmpty)
    }

    @Test
    func aFailedDownloadCanBeTriedAgain() async throws {
        let attempts = Counter()
        let working = library()
        let downloads = try makeDownloads(StubServer { request in
            request.url?.path.contains("/stream") == true && attempts.next() == 1 ? .init(status: 500) : try working.reply(request)
        })
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.record(for: "one")?.state == .failed })
        #expect(downloads.video(for: Self.episode("one", 1)) == nil)

        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.record(for: "one")?.state == .finished })
    }

    @Test
    func waitingDownloadsKeepWaitingWithoutAConnection() async throws {
        let isAway = Switch()
        let working = library()
        let server = StubServer { request in
            // Offline between the question about what's allowed and the download itself.
            isAway.isOn && request.url?.path.hasSuffix("PlaybackInfo") == true
                ? .init(failure: URLError(.notConnectedToInternet)) : try working.reply(request)
        }
        let downloads = try makeDownloads(server)
        isAway.isOn = true
        await downloads.add([Self.episode("one", 1), Self.episode("two", 2)])
        #expect(downloads.visible.map(\.state) == [.waiting, .waiting])
        #expect(downloads.errorMessage == nil)

        isAway.isOn = false
        await downloads.restore()
        #expect(await eventually { downloads.finished.count == 2 })
    }

    /// Nothing tells the app that the library has restarted, so it has to ask.
    @Test
    func waitingDownloadsStartByThemselvesAfterAMomentWithoutTheLibrary() async throws {
        let attempts = Counter()
        let working = library()
        let server = StubServer { request in
            request.url?.path.hasSuffix("PlaybackInfo") == true && attempts.next() <= 2
                ? .init(failure: URLError(.networkConnectionLost)) : try working.reply(request)
        }
        let downloads = try makeDownloads(server)
        await downloads.add([Self.episode("one", 1), Self.episode("two", 2)])
        #expect(downloads.visible.map(\.state) == [.waiting, .waiting])
        #expect(await eventually { downloads.finished.count == 2 })
        #expect(downloads.errorMessage == nil)
    }

    @Test
    func aListThatCannotBeReadYetKeepsEveryDownload() async throws {
        let server = library()
        let first = try makeDownloads(server)
        await first.add([Self.episode("one", 1)])
        #expect(await eventually { first.finished.count == 1 })

        // Like an iPhone that nobody has unlocked since it started.
        let list = store.root.appending(path: "downloads.json")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: list.path)
        let downloads = try makeDownloads(server)
        #expect(downloads.visible.isEmpty)
        downloads.removeAll(exceptFor: ["ben"])
        await downloads.restore()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: list.path)
        await downloads.restore()
        #expect(downloads.finished.map(\.item.id) == ["one"])
        #expect(downloads.video(for: Self.episode("one", 1)) != nil)
    }

    @Test
    func aConversionThatEndsEarlyCanBeTriedAgain() async throws {
        let working = library()
        let server = StubServer { request in
            let path = request.url?.path ?? ""
            if path.contains("converted") { return .init(data: Data("video".utf8)) }
            guard path.hasSuffix("PlaybackInfo") else { return try working.reply(request) }
            return .init(json: """
            {"MediaSources":[{"Id":"source","Container":"mkv","SupportsDirectPlay":false,"SupportsTranscoding":true,
              "TranscodingUrl":"/videos/converted.mp4","RunTimeTicks":36000000000}]}
            """)
        }
        let length = VideoLength(1_200)
        let downloads = DownloadsModel(
            account: try makeAccount(server), choices: SavedChoices(defaults: defaults), store: store,
            transfers: SystemTransfers(store: store, configuration: server.configuration),
            videoLength: { _ in length.seconds }
        )
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.record(for: "one")?.state == .failed })
        #expect(downloads.video(for: Self.episode("one", 1)) == nil)

        length.seconds = 3_595
        await downloads.resume(try #require(downloads.record(for: "one")))
        #expect(await eventually { downloads.record(for: "one")?.state == .finished })
    }

    @Test
    func aDeletedTitleDoesNotKeepTheOthersFromUpdating() async throws {
        let isLater = Switch()
        let working = library()
        let server = StubServer { request in
            guard isLater.isOn, request.httpMethod == "GET" else { return try working.reply(request) }
            return request.url?.path == "/Items/two"
                ? .init(json: #"{"Id":"two","Name":"Episode 2","Type":"Episode","UserData":{"Played":true}}"#) : .init(status: 404)
        }
        let downloads = try makeDownloads(server)
        await downloads.add([Self.episode("one", 1), Self.episode("two", 2)])
        #expect(await eventually { downloads.finished.count == 2 })
        isLater.isOn = true
        await downloads.sync()
        #expect(downloads.watched.map(\.item.id) == ["two"])
        #expect(downloads.finished.count == 2)
    }

    @Test
    func aNewChoiceAboutMobileDataAppliesToPausedDownloadsToo() async throws {
        let downloads = try makeDownloads(library())
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.finished.count == 1 })
        var record = DownloadRecord(item: Self.episode("two", 2), userID: "ben")
        record.state = .paused
        store.save([record])
        store.write(Data("halfway".utf8), to: store.resumeURL(for: record.id))
        let reopened = try makeDownloads(library())
        await reopened.setUsesCellular(true)
        #expect(!FileManager.default.fileExists(atPath: store.resumeURL(for: record.id).path))
        #expect(reopened.record(for: "two")?.state == .paused)
    }

    @Test
    func aTitleInSeveralLanguagesWaitsForAChoice() async throws {
        let working = library()
        let server = StubServer { request in
            if request.url?.lastPathComponent == "stream.mp4" {
                #expect(request.url?.query() == "AudioStreamIndex=2")
            }
            guard request.url?.lastPathComponent == "PlaybackInfo" else { return try working.reply(request) }
            let sound = request.jsonBody?["AudioStreamIndex"] as? Int ?? 1
            return .init(json: """
            {"MediaSources":[{"Id":"source","Container":"avi","Size":5,"SupportsDirectPlay":false,"DefaultAudioStreamIndex":\(sound),
              "TranscodingUrl":"/videos/one/stream.mp4?AudioStreamIndex=\(sound)","MediaStreams":[
              {"Type":"Audio","Index":1,"Language":"eng"},{"Type":"Audio","Index":2,"Language":"spa"}]}]}
            """)
        }
        let downloads = try makeDownloads(server)
        await downloads.choose(Self.episode("one", 1))
        #expect(downloads.visible.isEmpty)
        let question = try #require(downloads.languageQuestion)
        #expect(Set(question.languages.map(\.code)) == ["eng", "spa"])

        await downloads.add([question.title], language: question.languages.first { $0.code == "spa" })
        #expect(await eventually { downloads.finished.count == 1 })
        #expect(downloads.record(for: "one")?.audioLanguage == "spa")
    }

    @Test("An original that's silent here is fetched again with new sound, once")
    func aSilentDownloadGetsNewSound() async throws {
        let working = library()
        let server = StubServer { request in
            guard request.url?.lastPathComponent == "PlaybackInfo" else { return try working.reply(request) }
            let isOriginal = request.jsonBody?["EnableDirectPlay"] as? Bool == true
            #expect(request.jsonBody?["AllowAudioStreamCopy"] as? Bool == isOriginal)
            return .init(json: """
            {"MediaSources":[{"Id":"source","Container":"mp4","Size":5,"SupportsDirectPlay":\(isOriginal),
              "TranscodingUrl":"/videos/one/stream.mp4?new","MediaStreams":[{"Type":"Audio","Index":1}]}]}
            """)
        }
        let account = try makeAccount(server)
        let downloads = DownloadsModel(
            account: account, choices: SavedChoices(defaults: defaults), store: store,
            transfers: SystemTransfers(store: store, configuration: server.configuration),
            freeBytes: { nil }, hasSound: { _ in false }
        )
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.finished.count == 1 })
        #expect(downloads.record(for: "one")?.makesNewSound == true)
        #expect(server.requestedPaths.filter { $0.hasSuffix("/stream") || $0.hasSuffix("/stream.mp4") }
            == ["/Videos/one/stream", "/videos/one/stream.mp4"])
    }

    /// Nobody is asked when there's nothing to choose, or when the library can't say.
    @Test(arguments: [200, 500])
    func aTitleWithoutAChoiceIsAddedRightAway(status: Int) async throws {
        let working = library()
        let downloads = try makeDownloads(StubServer { request in
            status != 200 && request.url?.lastPathComponent == "PlaybackInfo" ? .init(status: status) : try working.reply(request)
        })
        await downloads.choose(Self.episode("one", 1))
        #expect(downloads.languageQuestion == nil)
        #expect(downloads.record(for: "one") != nil)
    }

    @Test
    func aLibraryThatForbidsDownloadsSaysSo() async throws {
        let downloads = try makeDownloads(StubServer { _ in
            .init(json: #"{"Policy":{"EnableContentDownloading":false}}"#)
        })
        await downloads.add([Self.episode("one", 1)])
        #expect(downloads.visible.isEmpty)
        #expect(downloads.errorMessage?.contains("doesn't allow downloads") == true)
    }

    @Test
    func thePlaceReachesTheServerOnceItAnswersAgain() async throws {
        let isAway = Switch()
        let working = library()
        let server = StubServer { request in
            isAway.isOn ? .init(status: 503) : try working.reply(request)
        }
        let account = try makeAccount(server)
        let downloads = makeDownloads(server, account: account)
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.finished.count == 1 })

        isAway.isOn = true
        let controller = PlaybackController(
            client: try #require(account.client),
            item: Self.episode("one", 1),
            preferencesStore: PlaybackPreferencesStore(defaults: defaults),
            copyStore: VideoCopyStore(defaults: defaults),
            localVideos: downloads,
            handleFailure: { UserFacingError.message(for: $0) }
        )
        await controller.prepare()
        #expect(controller.isLocal)
        #expect(controller.errorMessage == nil)
        #expect(!controller.canFindSubtitles)
        controller.stop()
        #expect(downloads.stopped(itemID: "one", at: 60) != nil)
        #expect(downloads.record(for: "one")?.item.userData?.playbackPositionTicks == 600_000_000)

        await downloads.sync()
        let pending = OfflineProgressStore(defaults: defaults)
        #expect(pending.pending(for: "ben").map(\.positionTicks) == [600_000_000])

        isAway.isOn = false
        await downloads.sync()
        #expect(pending.pending(for: "ben").isEmpty)
        #expect(server.requestedPaths.contains("/UserItems/one/UserData"))
    }

    @Test
    func aFullDeviceIsExplainedInsteadOfFillingUp() async throws {
        let server = library()
        let downloads = makeDownloads(server, account: try makeAccount(server), freeBytes: 400_000_000)
        await downloads.add([Self.episode("one", 1)])
        #expect(downloads.visible.map(\.state) == [.failed])
        #expect(downloads.errorMessage == DownloadProblem.full.errorDescription)
        #expect(!server.requestedPaths.contains { $0.contains("/stream") })
    }

    @Test
    func whatOnePersonWatchedNeverMarksAnotherPersonsDownloads() async throws {
        let gate = Gate()
        let library = library()
        let isSyncing = Switch()
        let server = StubServer { request in
            guard isSyncing.isOn, request.url?.path == "/Items/one" else { return try library.reply(request) }
            return .init(
                json: #"{"Id":"one","Name":"Episode 1","Type":"Episode","UserData":{"PlaybackPositionTicks":0,"Played":true}}"#,
                gate: gate
            )
        }
        let account = try makeAccount(server)
        try CredentialStore(dataStore: credentials).save(StubServer.session(user: "ana"))
        let downloads = makeDownloads(server, account: account)
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.finished.count == 1 })
        let ana = try #require(try CredentialStore(dataStore: credentials).loadProfiles().first { $0.session.userID == "ana" })
        let ben = try #require(account.savedProfiles.first)
        try account.switchProfile(ana)
        await downloads.add([Self.episode("one", 1)])
        #expect(await eventually { downloads.finished.count == 1 })

        // Ana's answer arrives when Ben is watching.
        isSyncing.isOn = true
        let syncing = Task { await downloads.sync() }
        #expect(await eventually { gate.isReached })
        try account.switchProfile(ben)
        gate.open()
        await syncing.value
        #expect(downloads.record(for: "one")?.item.userData?.played != true)
    }

    private func makeAccount(_ server: StubServer) throws -> AccountModel {
        let credentialStore = CredentialStore(dataStore: credentials)
        try credentialStore.save(StubServer.session(user: "ben"))
        return AppState.forTest(store: credentialStore, server: server, defaults: defaults).account
    }

    private func makeDownloads(_ server: StubServer, account: AccountModel? = nil) throws -> DownloadsModel {
        makeDownloads(server, account: try account ?? makeAccount(server))
    }

    private func makeDownloads(
        _ server: StubServer, account: AccountModel, freeBytes: Int64? = nil
    ) -> DownloadsModel {
        DownloadsModel(
            account: account, choices: SavedChoices(defaults: defaults), store: store,
            transfers: SystemTransfers(store: store, configuration: server.configuration),
            retryDelay: .milliseconds(50), freeBytes: { freeBytes }
        )
    }

    nonisolated private static func episode(_ id: String, _ number: Int) -> JellyfinItem {
        JellyfinItem(
            id: id, name: "Episode \(number)", type: "Episode", overview: nil, productionYear: nil,
            parentIndexNumber: 1, indexNumber: number, seriesID: "show",
            runTimeTicks: 36_000_000_000, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }

    private func library() -> StubServer {
        StubServer { request in
            let path = request.url?.path ?? ""
            if path.contains("/stream") { return .init(data: Data("video".utf8)) }
            if path.hasSuffix("Stream.vtt") { return .init(data: Data("WEBVTT\n\n00:01.000 --> 00:02.000\nHello\n".utf8)) }
            if path.hasSuffix("PlaybackInfo") {
                return .init(json: """
                {"MediaSources":[{"Id":"source","Container":"mp4","Size":5,"SupportsDirectPlay":true,
                  "MediaStreams":[{"Type":"Subtitle","Index":2,"Language":"eng","IsTextSubtitleStream":true}]}]}
                """)
            }
            if path == "/Items" || path.hasSuffix("/ben/Items") {
                return .init(json: """
                {"Items":[
                  {"Id":"one","Name":"Episode 1","Type":"Episode","SeriesId":"show","ParentIndexNumber":1,"IndexNumber":1},
                  {"Id":"two","Name":"Episode 2","Type":"Episode","SeriesId":"show","ParentIndexNumber":1,"IndexNumber":2}
                ],"TotalRecordCount":2}
                """)
            }
            return .init(json: #"{"Id":"one","Name":"Episode 1","Type":"Episode"}"#)
        }
    }
}

private final class VideoLength: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double

    init(_ value: Double) { self.value = value }

    var seconds: Double {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}

private final class Switch: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isOn: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}
