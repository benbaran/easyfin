@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct AppStateTests {
    private let store = CredentialStore(dataStore: MemoryCredentials())

    @Test
    func restoresTheLastProfileAndLoadsHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        #expect(appState.account.session?.userID == "ben")
        #expect(appState.account.savedProfiles.count == 2)

        await appState.home.load()
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(appState.home.hasLoadedLibraries)
        #expect(appState.home.librariesErrorMessage == nil)
    }

    @Test
    func asksWhoIsWatchingOnlyWhenSeveralPeopleShareTheDevice() async throws {
        try store.save(StubServer.session(user: "ana"))
        #expect(try !makeAppState(server: homeServer()).account.isChoosingProfile)

        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        #expect(appState.account.isChoosingProfile)
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        try await appState.chooseProfile(ana)
        #expect(!appState.account.isChoosingProfile)
        #expect(appState.account.session?.userID == "ana")

        // Choosing the profile that was used last keeps it signed in.
        let reopened = try makeAppState(server: homeServer())
        let last = try #require(reopened.account.savedProfiles.first { $0.session.userID == "ana" })
        try await reopened.chooseProfile(last)
        #expect(!reopened.account.isChoosingProfile)
        #expect(reopened.account.session?.userID == "ana")
    }

    @Test
    func siriAndSpotlightFindPlayAndShowTitles() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            let path = request.url?.path ?? ""
            let query = request.url?.query() ?? ""
            if path == "/Items" {
                return .init(json: query.contains("includeItemTypes=Movie")
                    ? StubServer.items(["film"]) : query.contains("includeItemTypes=Series")
                    ? StubServer.items(["show"], type: "Series") : StubServer.items([]))
            }
            if path == "/Items/show" {
                return .init(json: #"{"Id":"show","Name":"Show","Type":"Series"}"#)
            }
            if path == "/Items/film" {
                return .init(json: #"{"Id":"film","Name":"Film","Type":"Movie"}"#)
            }
            if path.hasSuffix("NextUp") {
                return .init(json: StubServer.items(["episode"], type: "Episode"))
            }
            if path.hasPrefix("/Items/") {
                return .init(status: 404)
            }
            return .init(json: StubServer.items([]))
        })
        #expect(try await appState.outsideRequests.titles(named: "sho").map(\.id) == ["film", "show"])

        await appState.outsideRequests.showTitle(id: "film")
        #expect(appState.outsideRequests.titleToShow?.id == "film")
        #expect(appState.nowPlaying.playback == nil)

        // A show starts with the episode that comes next.
        await appState.outsideRequests.playTitle(id: "show")
        #expect(await eventually { appState.nowPlaying.playback?.item.id == "episode" })
        appState.nowPlaying.closePlayer()

        await appState.outsideRequests.playTitle(id: "deleted")
        #expect(appState.account.errorMessage != nil)

        await appState.outsideRequests.continueWatching()
        #expect(appState.nowPlaying.playback?.item.id == "episode")
        appState.nowPlaying.closePlayer()
    }

    @Test
    func homeShowsWhatIsNewInEachLibrary() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            let path = request.url?.path ?? ""
            let query = request.url?.query() ?? ""
            if path.hasSuffix("Views") {
                return .init(json: """
                {"Items":[
                  {"Id":"movies","Name":"Movies","Type":"CollectionFolder","CollectionType":"movies"},
                  {"Id":"empty","Name":"Home Videos","Type":"CollectionFolder","CollectionType":"homevideos"},
                  {"Id":"sets","Name":"Collections","Type":"CollectionFolder","CollectionType":"boxsets"},
                  {"Id":"music","Name":"Music","Type":"CollectionFolder","CollectionType":"music"}
                ],"TotalRecordCount":4}
                """)
            }
            if path.hasSuffix("Latest") {
                if query.contains("parentId=movies") {
                    return .init(json: #"[{"Id":"film","Name":"Film","Type":"Movie"}]"#)
                }
                if query.contains("parentId=music") {
                    return .init(json: #"[{"Id":"album","Name":"Album","Type":"MusicAlbum"}]"#)
                }
                return .init(json: query.contains("parentId=sets") ? #"[{"Id":"set","Name":"Set"}]"# : "[]")
            }
            return .init(json: StubServer.items([]))
        })
        await appState.home.load()
        #expect(appState.home.recentlyAdded.map(\.title) == ["Recently Added in Movies", "Recently Added in Music"])
        #expect(appState.home.latestItems.map(\.id) == ["film"])
        #expect(appState.home.noticeMessage == nil)
    }

    @Test
    func aProblemWithLibrariesIsExplainedWithoutSigningOut() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 500) })
        await appState.home.load()
        #expect(appState.home.librariesErrorMessage != nil)
        #expect(!appState.home.hasLoadedLibraries)
        #expect(appState.account.session != nil)
    }

    @Test
    func aRejectedSignInIsForgottenAndTheOtherPeopleCanGoOn() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let library = homeServer()
        let appState = try makeAppState(server: StubServer { request in
            let isRejected = request.value(forHTTPHeaderField: "Authorization")?.contains("token-ben") == true
            return isRejected ? .init(status: 401) : try library.reply(request)
        })
        await appState.home.load()
        #expect(await eventually { appState.account.savedProfiles.map(\.session.userID) == ["ana"] })
        #expect(appState.account.isChoosingProfile)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.account.errorMessage == AccountModel.sessionExpiredMessage)

        let ana = try #require(appState.account.savedProfiles.first)
        try await appState.chooseProfile(ana)
        #expect(!appState.account.isChoosingProfile)
        #expect(appState.account.errorMessage == nil)
    }

    @Test
    func aRejectedSignInReturnsToSignInWhenNobodyElseIsHere() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 401) })
        await appState.home.load()
        #expect(await eventually { appState.account.session == nil })
        #expect(appState.account.savedProfiles.isEmpty)
        #expect(appState.account.errorMessage == AccountModel.sessionExpiredMessage)
    }

    @Test
    func leavingHomeWhileItLoadsStillFillsTheOtherScreens() async throws {
        try store.save(StubServer.session(user: "ana"))
        let library = homeServer()
        let answers = Gate()
        let server = StubServer { request in
            try library.reply(request).held(by: answers)
        }
        let appState = try makeAppState(server: server)
        let screen = Task { await appState.home.loadIfNeeded() }
        #expect(await eventually { !server.requestedPaths.isEmpty })
        screen.cancel()
        answers.open()
        #expect(await eventually { appState.home.hasLoadedLibraries && !appState.home.isLoading })
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(appState.home.librariesErrorMessage == nil)
    }

    @Test
    func aLostConnectionWhileApprovingACodeDoesNotEndTheSignIn() async throws {
        let isBack = Flag()
        let server = StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("QuickConnect/Connect") {
                defer { isBack.set() }
                return isBack.isSet
                    ? .init(json: #"{"Authenticated":true,"Secret":"secret","Code":"123456"}"#)
                    : .init(failure: URLError(.networkConnectionLost))
            }
            return .init(json: #"{"Id":"server","ServerName":"Home","Version":"12.4.0"}"#)
        }
        let appState = try makeAppState(server: server)
        #expect(try await !appState.account.isApproved("secret", at: StubServer.session(user: "ana").serverURL, with: server.urlSession))
        #expect(try await appState.account.isApproved("secret", at: StubServer.session(user: "ana").serverURL, with: server.urlSession))
    }

    @Test
    func oneRejectedRequestDoesNotSignAnyoneOut() async throws {
        try store.save(StubServer.session(user: "ana"))
        let server = StubServer { request in
            request.url?.path == "/Users/Me" ? .init() : .init(status: 401)
        }
        let appState = try makeAppState(server: server)
        await appState.home.load()
        #expect(appState.home.librariesErrorMessage != nil)
        #expect(await eventually { server.requestedPaths.contains("/Users/Me") })
        await appState.account.signInCheck?.value
        #expect(appState.account.session?.userID == "ana")
        #expect(try store.load()?.userID == "ana")
    }

    @Test
    func signInsThatCouldNotBeReadAtLaunchReturnOnceTheyCan() async throws {
        let locked = MemoryCredentials()
        let store = CredentialStore(dataStore: locked)
        try store.save(StubServer.session(user: "ana"))
        locked.isLocked = true
        let server = homeServer()
        let appState = AppState(credentialStore: store, defaults: try newDefaults()) { server.client(for: $0) }
        #expect(appState.account.session == nil)
        await appState.connectionMayHaveChanged()
        #expect(appState.account.session == nil)

        locked.isLocked = false
        await appState.connectionMayHaveChanged()
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.account.errorMessage == nil)
    }

    @Test
    func watchingAwayFromHomeSwitchesAddressesAndKeepsTheProfile() async throws {
        try store.save(StubServer.session(user: "ana"))
        let isHome = Flag()
        isHome.set()
        let server = StubServer { request in
            let isHomeAddress = request.url?.host() == "library.test"
            guard isHomeAddress == isHome.isSet else { return .init(status: 503) }
            return request.url?.path == "/System/Info/Public"
                ? .init(json: #"{"Id":"server","ServerName":"Home"}"#)
                : .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
        }
        let appState = AppState(
            credentialStore: store,
            defaults: try newDefaults(),
            locator: ServerLocator(urlSession: server.urlSession, nearby: { [] })
        ) { server.client(for: $0) }
        let profileID = try #require(appState.account.savedProfiles.first?.id)
        await appState.home.load()
        #expect(appState.account.server?.id == "server")

        await #expect(throws: AwayAddressError.self) {
            try await appState.account.setAwayAddress("away.test")
        }
        isHome.clear()
        try await appState.account.setAwayAddress("away.test")
        #expect(appState.account.server?.awayAddress == URL(string: "https://away.test"))

        await appState.connectionMayHaveChanged()
        let session = try #require(appState.account.session)
        #expect(session.address == URL(string: "https://away.test"))
        #expect(SavedProfile.identifier(for: session) == profileID)
        #expect(!appState.home.libraries.isEmpty)

        isHome.set()
        await appState.connectionMayHaveChanged()
        #expect(appState.account.session?.address.host() == "library.test")
        appState.account.removeAwayAddress()
        #expect(appState.account.server?.awayAddress == nil)
    }

    @Test
    func aServerWithANewAddressIsFoundNearby() async throws {
        let old = try #require(URL(string: "http://192.0.2.1:8096"))
        let new = try #require(URL(string: "http://192.0.2.9:8096"))
        try store.save(JellyfinSession(serverURL: old, accessToken: "token", userID: "ana", username: "ana"))
        let defaults = try newDefaults()
        SavedServerStore(defaults: defaults).remember(.init(id: "server", name: "Home", address: old, version: nil))
        let server = StubServer { request in
            request.url?.host() == "192.0.2.9"
                ? .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
                : .init(status: 503)
        }
        let appState = AppState(
            credentialStore: store,
            defaults: defaults,
            locator: ServerLocator(
                urlSession: server.urlSession,
                nearby: { [.init(id: "server", name: "Home", address: new, version: nil)] }
            )
        ) { server.client(for: $0) }
        await appState.home.load()
        #expect(appState.account.session?.address == new)
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(appState.home.librariesErrorMessage == nil)
    }

    @Test
    func switchingProfilesReplacesWhatIsOnHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        let revision = appState.account.revision

        try await appState.switchProfile(ana)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.account.revision > revision)
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(try store.load()?.userID == "ana")
    }

    @Test
    func removingAProfileShowsTheNextOnesHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        let ben = try #require(appState.account.savedProfiles.first { $0.session.userID == "ben" })
        try appState.removeProfile(ben)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.home.libraries.isEmpty)
        #expect(await eventually { appState.home.hasLoadedLibraries && !appState.home.isLoading })
    }

    @Test
    func removingSomeoneElsesProfileChangesNothingForWhoeverIsWatching() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        let revision = appState.account.revision
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        try appState.removeProfile(ana)
        #expect(appState.account.savedProfiles.map(\.session.userID) == ["ben"])
        #expect(appState.account.session?.userID == "ben")
        #expect(appState.account.revision == revision)
        #expect(!appState.home.libraries.isEmpty)
    }

    @Test
    func aLibraryThatMovedIsCheckedBeforeEveryoneThereMovesAlong() async throws {
        let old = "https://old.test"
        let server = StubServer { request in
            switch request.url?.host() {
            case "new.test":
                return request.url?.path == "/System/Info/Public"
                    ? .init(json: #"{"Id":"server","ServerName":"Home"}"#)
                    : .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
            case "neighbor.test":
                return .init(json: #"{"Id":"other","ServerName":"Neighbor"}"#)
            default:
                return .init(status: 503)
            }
        }
        let defaults = try newDefaults()
        let home = DiscoveredServer(id: "server", name: "Home", address: try #require(URL(string: old)), version: nil)
        SavedServerStore(defaults: defaults).remember(home)
        for user in ["ana", "ben"] {
            try store.save(StubServer.session(user: user, address: old).at(home))
        }
        func open() -> AppState {
            AppState(
                credentialStore: store, defaults: defaults,
                locator: ServerLocator(urlSession: server.urlSession, nearby: { [] })
            ) { server.client(for: $0) }
        }
        let appState = open()
        await appState.home.load()
        #expect(appState.home.librariesErrorMessage != nil)
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        let identifiers = Set(appState.account.savedProfiles.map(\.id))

        await #expect(throws: ProfileChangeError.anotherLibrary) { try await appState.setAddress("neighbor.test", for: ana) }
        await #expect(throws: ProfileChangeError.noAnswer) { try await appState.setAddress("nowhere.test", for: ana) }
        #expect(appState.account.session?.address.absoluteString == old)

        try await appState.setAddress("new.test", for: ana)
        #expect(appState.account.session?.address.absoluteString == "https://new.test")
        #expect(appState.account.savedProfiles.allSatisfy { appState.account.address(of: $0).host() == "new.test" })
        #expect(await eventually { !appState.home.libraries.isEmpty })

        // The next launch goes straight there, with the same profiles.
        let reopened = open()
        #expect(reopened.account.session?.address.absoluteString == "https://new.test")
        #expect(Set(reopened.account.savedProfiles.map(\.id)) == identifiers)
    }

    @Test
    func changingSomeoneElsesProfileUsesTheirSignInOnlyOnTheirServer() async throws {
        let isAway = Flag()
        let used = Uses()
        let server = StubServer { request in
            if request.url?.path == "/System/Info/Public" {
                return .init(json: #"{"Id":"\#(isAway.isSet ? "other" : "server")","ServerName":"Home"}"#)
            }
            if request.url?.path == "/Users/Password" {
                used.add(request.value(forHTTPHeaderField: "Authorization") ?? "")
                return .init(status: request.jsonBody?["CurrentPw"] as? String == "old" ? 204 : 401)
            }
            return .init(json: StubServer.items([]))
        }
        for user in ["ana", "ben"] { try store.save(StubServer.session(user: user, address: "http://192.0.2.1:8096")) }
        let appState = try makeAppState(server: server)
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        try await appState.account.changePassword(of: ana, from: "old", to: "new")
        #expect(used.all.count == 1)
        #expect(used.all.first?.contains("token-ana") == true)

        // Someone else's ended sign-in doesn't sign out whoever is watching.
        do {
            try await appState.account.changePassword(of: ana, from: "ended", to: "new")
            Issue.record("The library refused this.")
        } catch {
            #expect(appState.account.presentableMessage(for: error, changing: ana)
                == ProfileChangeError.signInEnded.errorDescription)
        }
        #expect(appState.account.session?.userID == "ben")

        isAway.set()
        await #expect(throws: JellyfinClientError.self) {
            try await appState.account.changePassword(of: ana, from: "old", to: "new")
        }
        #expect(used.all.count == 2)
    }

    @Test
    func aNewPictureIsSentSmallAndShowsRightAway() async throws {
        let sent = Uses()
        let server = StubServer { request in
            if request.url?.path == "/UserImage" {
                sent.add(request.value(forHTTPHeaderField: "Content-Type") ?? "")
                return .init(status: 204)
            }
            return .init(json: StubServer.items([]))
        }
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: server)
        let ana = try #require(appState.account.savedProfiles.first)
        await #expect(throws: ProfileChangeError.unreadablePicture) {
            try await appState.account.setPicture(Data("text".utf8), of: ana)
        }
        #expect(sent.all.isEmpty)
        let photo = TestPicture.png(width: 800, height: 600)
        try await appState.account.setPicture(photo, of: ana)
        #expect(sent.all == ["image/jpeg"])
        let picture = try #require(appState.account.newPictures[ana.id].flatMap(PlatformImage.init(data:)))
        #expect(picture.size.width == picture.size.height)
    }

    @Test
    func comingBackShowsWhatWasWatchedElsewhere() async throws {
        try store.save(StubServer.session(user: "ana"))
        let hasWatchedMore = Flag()
        let appState = try makeAppState(server: StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("Views") {
                return .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
            }
            guard path == "/UserItems/Resume" else { return .init(json: StubServer.items([])) }
            return .init(json: """
            {"Items":[{"Id":"film","Name":"Film","Type":"Movie",
            "UserData":{"PlaybackPositionTicks":\(hasWatchedMore.isSet ? 900 : 100)}}],"TotalRecordCount":1}
            """)
        })
        await appState.home.load()
        #expect(appState.home.resumeItems.first?.userData?.playbackPositionTicks == 100)
        hasWatchedMore.set()
        await appState.connectionMayHaveChanged()
        #expect(appState.home.resumeItems.first?.userData?.playbackPositionTicks == 900)
        #expect(!appState.home.libraries.isEmpty)
    }

    @Test
    func refreshingProgressNeverCutsAFullLoadShort() async throws {
        try store.save(StubServer.session(user: "ana"))
        let library = homeServer()
        let answers = Gate()
        let appState = try makeAppState(server: StubServer { request in
            try library.reply(request).held(by: answers)
        })
        let load = Task { await appState.home.load() }
        #expect(await eventually { appState.home.isLoading })
        let progress = Task { await appState.home.loadProgress() }
        await Task.yield()
        answers.open()
        await progress.value
        await load.value
        #expect(appState.home.hasLoadedLibraries)
        #expect(!appState.home.isLoading)
    }

    @Test
    func anotherServerAtTheSameAddressNeverSeesTheSignIn() async throws {
        let address = "http://192.168.1.5:8096"
        let mine = DiscoveredServer(id: "mine", name: "Mine", address: try #require(URL(string: address)), version: nil)
        try store.save(StubServer.session(user: "ana", address: address).at(mine))
        let defaults = try newDefaults()
        SavedServerStore(defaults: defaults).remember(mine)
        // Someone else signed in to the other server on this device.
        SavedServerStore(defaults: defaults).remember(.init(id: "theirs", name: "Theirs", address: mine.address, version: nil))
        let isHome = Flag()
        let sawSignIn = Flag()
        let server = StubServer { request in
            if request.url?.path == "/System/Info/Public" {
                return .init(json: #"{"Id":"\#(isHome.isSet ? "mine" : "theirs")","ServerName":"Server"}"#)
            }
            guard isHome.isSet else {
                if request.value(forHTTPHeaderField: "Authorization")?.contains("token-ana") == true { sawSignIn.set() }
                return .init(status: 401)
            }
            return .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
        }
        let appState = AppState(
            credentialStore: store,
            defaults: defaults,
            locator: ServerLocator(urlSession: server.urlSession, nearby: { [] })
        ) { server.client(for: $0) }
        await appState.home.load()
        #expect(appState.account.server?.id == "mine")
        #expect(appState.home.librariesErrorMessage == AccountModel.elsewhereMessage)
        #expect(!sawSignIn.isSet)
        #expect(appState.account.session?.userID == "ana")

        isHome.set()
        await appState.connectionMayHaveChanged()
        #expect(appState.home.libraries.map(\.name) == ["Movies"])
        #expect(appState.home.librariesErrorMessage == nil)
    }

    @Test
    func theNextProfileNeverSeesThePreviousProfilesHome() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        await appState.home.load()
        #expect(!appState.home.libraries.isEmpty)
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })

        try appState.account.switchProfile(ana)
        #expect(appState.home.libraries.isEmpty)
        #expect(!appState.home.hasLoadedLibraries)
    }

    @Test
    func signingOutForgetsEveryProfileAndEndsEachSessionOnTheServer() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let server = homeServer()
        let appState = try makeAppState(server: server)
        appState.account.signOut()
        #expect(appState.account.session == nil)
        #expect(appState.account.savedProfiles.isEmpty)
        #expect(try store.loadProfiles().isEmpty)
        #expect(await eventually { server.requestedPaths.filter { $0 == "/Sessions/Logout" }.count == 2 })
    }

    @Test
    func signingOutWorksWhenTheServerIsUnreachable() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 503) })
        appState.account.signOut()
        #expect(appState.account.session == nil)
        #expect(try store.load() == nil)
        #expect(appState.account.errorMessage == nil)
    }

    @Test
    func musicContinuesAfterItsScreenClosesUntilSomethingElsePlays() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: homeServer())
        appState.nowPlaying.play(item("song", type: "Audio"))
        let music = try #require(appState.nowPlaying.playback)
#if os(macOS)
        // Music plays along the bottom of the Mac's window from the start.
        #expect(!appState.nowPlaying.isPlayerPresented)
#else
        #expect(appState.nowPlaying.isPlayerPresented)
        #expect(appState.nowPlaying.minimizedPlayback == nil)
#endif

        appState.nowPlaying.closePlayer()
        #expect(appState.nowPlaying.minimizedPlayback === music)
        appState.nowPlaying.showPlayer()
        #expect(appState.nowPlaying.playback === music)
        #expect(appState.nowPlaying.minimizedPlayback == nil)

        appState.nowPlaying.play(item("movie", type: "Movie"))
        #expect(appState.nowPlaying.playback !== music)
        appState.nowPlaying.closePlayer()
        #expect(appState.nowPlaying.playback == nil)
        #expect(!appState.nowPlaying.isPlayerPresented)
    }

    @Test
    func signingOutStopsMusic() throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: homeServer())
        appState.nowPlaying.play(item("song", type: "Audio"))
        appState.nowPlaying.closePlayer()
        appState.account.signOut()
        #expect(appState.nowPlaying.playback == nil)
    }

    @Test
    func recentSearchesStayWithTheirProfileUntilItIsRemoved() async throws {
        try store.save(StubServer.session(user: "ana"))
        try store.save(StubServer.session(user: "ben"))
        let appState = try makeAppState(server: homeServer())
        let ana = try #require(appState.account.savedProfiles.first { $0.session.userID == "ana" })
        let ben = try #require(appState.account.savedProfiles.first { $0.session.userID == "ben" })
        appState.account.rememberSearch("trains")

        try await appState.switchProfile(ana)
        #expect(appState.account.searches.isEmpty)
        appState.account.rememberSearch("comedy")
        #expect(appState.account.searches == ["comedy"])

        try await appState.switchProfile(ben)
        #expect(appState.account.searches == ["trains"])
        try appState.removeProfile(ben)
        #expect(appState.account.session?.userID == "ana")
        #expect(appState.account.searches == ["comedy"])
        appState.account.clearSearches()
        #expect(appState.account.searches.isEmpty)
    }

    @Test
    func removingFromContinueWatchingUpdatesHomeAndTellsTheServer() async throws {
        try store.save(StubServer.session(user: "ana"))
        let removed = Flag()
        let server = StubServer { request in
            let path = request.url?.path ?? ""
            if path == "/UserItems/film/UserData" {
                removed.set()
                return .init(json: #"{"PlaybackPositionTicks":0,"Played":false,"IsFavorite":true}"#)
            }
            if path.hasSuffix("Resume"), !removed.isSet {
                return .init(json: """
                {"Items":[{"Id":"film","Name":"Film","Type":"Movie","UserData":{"PlaybackPositionTicks":50}}],"TotalRecordCount":1}
                """)
            }
            return .init(json: StubServer.items([]))
        }
        let appState = try makeAppState(server: server)
        await appState.home.load()
        let film = try #require(appState.home.resumeItems.first)

        try await appState.actions.removeFromContinueWatching(film)
        #expect(appState.home.resumeItems.isEmpty)
        #expect(appState.actions.latestChange?.itemID == "film")
        #expect(appState.actions.latestChange?.userData.isFavorite == true)
    }

#if os(iOS)
    @Test
    func homeSharesWhatToContinueWithTheWidget() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            guard request.url?.path == "/UserItems/Resume" else { return .init(json: StubServer.items([])) }
            return .init(json: #"""
                {"Items":[{"Id":"film","Name":"Film","Type":"Movie","RunTimeTicks":36000000000,
                "UserData":{"PlaybackPositionTicks":9000000000,"PlayedPercentage":25,"Played":false}}],"TotalRecordCount":1}
                """#)
        })
        let suite = "AppStateTests.\(UUID().uuidString)"
        let shared = TopShelfStore(defaults: try #require(UserDefaults(suiteName: suite)), imageDirectory: nil)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let home = HomeModel(account: appState.account, playlists: appState.playlists, pictures: appState.pictures, topShelfStore: shared)
        await home.load()

        let title = try #require(shared.load()?.mostUseful.first)
        #expect(title.id == "film")
        #expect(title.subtitle == "45m left")
        #expect(title.progress == 0.25)

        // The next person's Home doesn't start with this one's videos, even before theirs have loaded.
        home.clear()
        #expect(shared.load() == nil)
    }
#endif

    @Test
    func aProblemWithAMenuActionIsExplainedAndChangesNothing() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { _ in .init(status: 500) })
        appState.actions.perform { try await $0.setFavorite(true, for: self.item("film", type: "Movie")) }
        #expect(await eventually { appState.actions.errorMessage != nil })
        #expect(appState.actions.latestChange == nil)
        appState.account.signOut()
        #expect(appState.actions.errorMessage == nil)
    }

    @Test
    func closingAVideoShowsWhereItStopped() async throws {
        try store.save(StubServer.session(user: "ana"))
        let appState = try makeAppState(server: StubServer { request in
            request.url?.path == "/Items/film"
                ? .init(json: #"{"Id":"film","Name":"Film","Type":"Movie","UserData":{"PlaybackPositionTicks":70}}"#)
                : .init(json: StubServer.items([]))
        })
        appState.nowPlaying.play(item("film", type: "Movie"))
        appState.nowPlaying.closePlayer()
        #expect(await eventually { appState.actions.latestChange?.userData.playbackPositionTicks == 70 })
    }

    private func item(_ id: String, type: String) -> JellyfinItem {
        JellyfinItem(
            id: id, name: id, type: type, overview: nil, productionYear: nil,
            runTimeTicks: nil, imageTags: nil, backdropImageTags: nil, userData: nil
        )
    }

    private func homeServer() -> StubServer {
        StubServer { request in
            request.url?.path.hasSuffix("Views") == true
                ? .init(json: StubServer.items(["Movies"], type: "CollectionFolder"))
                : .init(json: StubServer.items([]))
        }
    }

    private func newDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "CinewispTests.\(UUID().uuidString)"))
    }

    private func makeAppState(server: StubServer) throws -> AppState {
        AppState(
            credentialStore: store,
            defaults: try newDefaults(),
            locator: ServerLocator(urlSession: server.urlSession, nearby: { [] })
        ) { server.client(for: $0) }
    }
}

private final class Uses: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    var all: [String] { lock.withLock { values } }
    func add(_ value: String) { lock.withLock { values.append(value) } }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
    func clear() { lock.withLock { value = false } }
}
