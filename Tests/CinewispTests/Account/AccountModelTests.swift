@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct AccountModelTests: WholeAppTests {
    let store = CredentialStore(dataStore: MemoryCredentials())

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
}
