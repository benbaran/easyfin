@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct InvitationsModelTests {
    private let store = CredentialStore(dataStore: MemoryCredentials())
    private let library = MemberList()

    private func makeAppState() throws -> AppState {
        try store.save(StubServer.session(user: "ana"))
        let server = StubServer { [library] in library.answer($0) }
        let defaults = MemoryDefaults()
        let appState = AppState.forTest(store: store, server: server, defaults: defaults)
        appState.account.finishChoosingProfile()
        return appState
    }

    @Test
    func invitesSomeoneAndListsThemUntilTheyJoin() async throws {
        let appState = try makeAppState()
        await appState.account.locateServer()
        let invitations = appState.invitations
        #expect(await invitations.isAllowed() == true)

        let invitation = try await invitations.invite(" Sam ")
        #expect(invitation.username == "Sam")
        #expect(invitation.serverID == "server")
        #expect(invitation.libraryName == "Home")
        #expect(invitation.addresses.contains(StubServer.session(user: "ana").serverURL))
        #expect(library.passwords["Sam"] == invitation.temporaryPassword)

        // Accounts made elsewhere aren't these invitations' to change.
        library.add("Kim")
        try await invitations.load()
        #expect(invitations.waiting.map(\.name) == ["Sam"])

        let member = try #require(invitations.waiting.first)
        let again = try await invitations.inviteAgain(member)
        #expect(again.temporaryPassword != invitation.temporaryPassword)
        #expect(library.passwords["Sam"] == again.temporaryPassword)

        library.signIn("Sam")
        try await invitations.load()
        #expect(invitations.waiting.isEmpty)
        #expect(invitations.joined.map(\.name) == ["Sam"])

        // Whoever invited someone can delete their account, but nobody else's.
        try await invitations.remove(LibraryMember(id: "id-Kim", name: "Kim", hasJoined: false))
        #expect(library.passwords["Kim"] != nil)
        try await invitations.remove(try #require(invitations.joined.first))
        #expect(library.passwords["Sam"] == nil)
        #expect(invitations.joined.isEmpty)
    }

    @Test
    func someoneOnlyGetsTheChosenLibraries() async throws {
        let appState = try makeAppState()
        await appState.account.locateServer()
        let invitations = appState.invitations
        try await invitations.load()
        // Collections only show what someone may watch anyway.
        #expect(invitations.libraries.map(\.name) == ["Movies", "Shows"])
        let movies = try #require(invitations.libraries.first)

        _ = try await invitations.invite("Sam", toWatch: .only([movies.id]))
        #expect(library.access["Sam"] == ["collections", "movies"])
        // The server replaces every permission at once.
        #expect(library.keepsOtherPermissions)
        try await invitations.load()
        let sam = try #require(invitations.waiting.first)
        #expect(invitations.summary(of: try #require(sam.access)) == "Movies")

        try await invitations.setAccess(.everything, of: sam)
        #expect(library.access["Sam"] == [])
        #expect(invitations.waiting.first?.access == .everything)

        library.add("Kim")
        try await invitations.setAccess(.only([movies.id]), of: LibraryMember(id: "id-Kim", name: "Kim", hasJoined: true))
        #expect(library.access["Kim"] == [])
    }

    /// A new account can watch everything until the choice is saved, so it must not stay without it.
    @Test(arguments: [true, false])
    func nobodyGetsMoreThanWasChosen(canRemove: Bool) async throws {
        let appState = try makeAppState()
        await appState.account.locateServer()
        let invitations = appState.invitations
        library.refusesAccess = true
        library.refusesRemoval = !canRemove
        await #expect(throws: JellyfinClientError.requestFailed(500)) {
            try await invitations.invite("Sam", toWatch: .only(["movies"]))
        }
        #expect(library.passwords.keys.contains("Sam") == !canRemove)
        // Whoever invited them can see it, and remove it later.
        #expect(invitations.waiting.map(\.access) == (canRemove ? [] : [.everything]))
    }

    @Test
    func cancellingRemovesOnlySomeoneWhoHasNotJoined() async throws {
        let appState = try makeAppState()
        await appState.account.locateServer()
        let invitations = appState.invitations
        _ = try await invitations.invite("Sam")
        _ = try await invitations.invite("Lee")
        let sam = try #require(invitations.waiting.first { $0.name == "Sam" })
        let lee = try #require(invitations.waiting.first { $0.name == "Lee" })

        try await invitations.cancel(sam)
        #expect(library.passwords["Sam"] == nil)
        #expect(invitations.waiting.map(\.name) == ["Lee"])

        // Lee joined just before, while the list still showed them as waiting.
        library.signIn("Lee")
        try await invitations.cancel(lee)
        #expect(library.passwords["Lee"] != nil)
        #expect(invitations.waiting.isEmpty)
    }

    @Test
    func onlyPeopleWhoManageTheLibraryCanInvite() async throws {
        library.isManager = false
        #expect(try await makeAppState().invitations.isAllowed() == false)

        // Without an answer, nobody may be told that they're only a guest.
        library.unreachableHost = "library.test"
        #expect(try await makeAppState().invitations.isAllowed() == nil)
    }

    @Test
    func aNewLinkNeverReplacesThePasswordOfSomeoneWhoJoined() async throws {
        let appState = try makeAppState()
        await appState.account.locateServer()
        let invitations = appState.invitations
        let first = try await invitations.invite("Sam")
        let sam = try #require(invitations.waiting.first)

        // Sam joined just before, while the list still showed them as waiting.
        library.signIn("Sam")
        await #expect(throws: InvitationError.alreadyJoined("Sam")) { try await invitations.inviteAgain(sam) }
        #expect(library.passwords["Sam"] == first.temporaryPassword)
        #expect(invitations.joined.map(\.name) == ["Sam"])

        // The list belongs to this person and this library.
        try store.save(StubServer.session(user: "ben"))
        let ben = try #require(try store.loadProfiles().first { $0.session.userID == "ben" })
        try await appState.chooseProfile(ben)
        #expect(invitations.joined.isEmpty)
    }

#if os(iOS)
    @Test
    func openingAnInvitationAsksFirst() async throws {
        let appState = try makeAppState()
        let invitation = Invitation(
            libraryName: "Home",
            serverID: "server",
            addresses: [StubServer.session(user: "ana").serverURL],
            username: "Sam",
            temporaryPassword: "temporary"
        )
        let code = try #require(invitation.link?.fragment)
        await appState.outsideRequests.open(try #require(URL(string: "easyfin://invite?code=\(code)")))
        #expect(appState.outsideRequests.invitationToAccept == invitation)
        #expect(appState.account.session?.userID == "ana")

        await appState.outsideRequests.open(try #require(URL(string: "easyfin://invite?code=\(code.dropLast(9))")))
        #expect(appState.outsideRequests.invitationToAccept == nil)
        #expect(appState.account.errorMessage?.contains("invitation") == true)
    }

#endif
    @Test
    func joiningAtHomeKeepsTheAddressForLater() async throws {
        let appState = try makeAppState()
        let home = try #require(URL(string: "http://192.168.1.5:8096"))
        let away = try #require(URL(string: "https://off.test"))
        library.unreachableHost = "off.test"
        library.add("Sam", password: "temporary")
        let invitation = Invitation(
            libraryName: "Home", serverID: "server", addresses: [home, away], username: "Sam", temporaryPassword: "temporary"
        )
        await appState.home.load()
        #expect(appState.home.librariesErrorMessage != nil)
        try await appState.account.join(invitation, choosing: "my own password")
        #expect(appState.account.session?.username == "Sam")
        #expect(appState.account.session?.serverURL == home)
        #expect(appState.account.server?.awayAddress == away)
        #expect(appState.account.session?.serverID == "server")
        // Someone was signed in already, so Home has to change to the guest's.
        #expect(appState.home.librariesErrorMessage == nil)
        #expect(await eventually { appState.home.librariesErrorMessage != nil })
        #expect(library.passwords["Sam"] == "my own password")
    }
}

/// The accounts in a library.
private final class MemberList: @unchecked Sendable {
    private struct Member {
        var name: String
        var password: String
        var hasJoined = false
        /// Empty for everything.
        var libraries: [String] = []
    }

    private let lock = NSLock()
    private var members: [Member] = []
    var isManager = true
    var unreachableHost: String?
    var refusesAccess = false
    var refusesRemoval = false
    private(set) var keepsOtherPermissions = false

    var access: [String: [String]] {
        lock.withLock { Dictionary(uniqueKeysWithValues: members.map { ($0.name, $0.libraries) }) }
    }

    var passwords: [String: String] {
        lock.withLock { Dictionary(uniqueKeysWithValues: members.map { ($0.name, $0.password) }) }
    }

    func add(_ name: String, password: String = "") {
        lock.withLock { members.append(Member(name: name, password: password)) }
    }

    func signIn(_ name: String) {
        lock.withLock {
            for index in members.indices where members[index].name == name { members[index].hasJoined = true }
        }
    }

    private func json(_ member: Member) -> String {
        let libraries = member.libraries.map { #""\#($0)""# }.joined(separator: ",")
        let policy = #"{"EnableAllFolders":\#(member.libraries.isEmpty),"EnabledFolders":[\#(libraries)],"MaxActiveSessions":3}"#
        return #"{"Id":"id-\#(member.name)","Name":"\#(member.name)","Policy":\#(policy)"#
            + (member.hasJoined ? #","LastLoginDate":"2026-12-26T22:31:50Z"}"# : "}")
    }

    private func information(at path: String) -> StubServer.Reply {
        switch path {
        case "/System/Info/Public": .init(json: #"{"Id":"server","ServerName":"Home","Version":"12.4.0"}"#)
        case "/Users/Me": .init(json: #"{"Policy":{"IsAdministrator":\#(isManager)}}"#)
        case "/Users": .init(json: "[\(members.map(json).joined(separator: ","))]")
        case "/Library/MediaFolders":
            .init(json: #"""
            {"Items":[{"Id":"movies","Name":"Movies","CollectionType":"movies"},{"Id":"shows","Name":"Shows"},
            {"Id":"collections","Name":"Collections","CollectionType":"boxsets"}]}
            """#)
        default:
            members.first { path == "/Users/id-\($0.name)" }.map { .init(json: json($0)) } ?? .init(status: 404)
        }
    }

    private func changeAccess(at path: String, to policy: [String: Any]) -> StubServer.Reply {
        guard !refusesAccess, let index = members.firstIndex(where: { path == "/Users/id-\($0.name)/Policy" }) else {
            return .init(status: 500)
        }
        keepsOtherPermissions = policy["MaxActiveSessions"] as? Int == 3
        members[index].libraries = policy["EnabledFolders"] as? [String] ?? []
        return .init(status: 204)
    }

    func answer(_ request: URLRequest) -> StubServer.Reply {
        if request.url?.host() == unreachableHost {
            return .init(failure: URLError(.cannotConnectToHost))
        }
        let path = request.url?.path ?? ""
        let body = request.jsonBody ?? [:]
        return lock.withLock {
            switch (request.httpMethod ?? "GET", path) {
            case ("GET", _):
                return information(at: path)
            case ("POST", "/Users/New"):
                let member = Member(name: body["Name"] as? String ?? "", password: body["Password"] as? String ?? "")
                members.append(member)
                return .init(json: json(member))
            case ("POST", "/Users/AuthenticateByName"):
                guard let member = members.first(where: { $0.name == body["Username"] as? String }),
                      member.password == body["Pw"] as? String else { return .init(status: 401) }
                return .init(json: #"{"AccessToken":"token","User":\#(json(member))}"#)
            case ("DELETE", _):
                guard !refusesRemoval else { return .init(status: 500) }
                members.removeAll { path == "/Users/id-\($0.name)" }
                return .init(status: 204)
            case ("POST", "/Users/Password"):
                // Without an account in the address, it's the person who's signed in.
                let query = request.url?.query() ?? ""
                let identifier = query.isEmpty ? "id-Sam" : query.replacingOccurrences(of: "userId=", with: "")
                for index in members.indices where "id-\(members[index].name)" == identifier {
                    members[index].password = body["NewPw"] as? String ?? ""
                }
                return .init(status: 204)
            default:
                return changeAccess(at: path, to: body)
            }
        }
    }
}
