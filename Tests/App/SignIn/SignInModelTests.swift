@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(2)))
struct SignInModelTests: WholeAppTests {
    let store = CredentialStore(dataStore: MemoryCredentials())
    private let model = SignInModel()

    @Test
    func pressingALibraryTwiceConnectsOnce() async throws {
        let gate = Gate()
        let server = StubServer { _ in .init(json: Self.library, gate: gate) }
        let appState = try makeAppState(server: server)
        let candidate = DiscoveredServer(id: "home", name: "Home", address: try address, version: nil)

        let first = Task { await model.connect(to: candidate, appState: appState) }
        #expect(await eventually { gate.isReached })
        let asked = server.requestedPaths.count
        #expect(await model.connect(to: candidate, appState: appState) == nil)
        #expect(server.requestedPaths.count == asked)
        gate.open()
        #expect(await first.value?.id == "home")
        #expect(model.library?.id == "home")
        #expect(!model.isWorking)
    }

    @Test
    func pressingSignInTwiceSignsInOnce() async throws {
        let server = StubServer { request in
            request.url?.path == "/Users/AuthenticateByName"
                ? .init(json: #"{"AccessToken":"token","User":{"Id":"ana","Name":"Ana"}}"#)
                : .init(json: Self.library)
        }
        let appState = try await connected(to: server)
        model.username = "Ana"
        model.password = "secret"
        let first = try #require(model.signIn(appState: appState))
        #expect(model.signIn(appState: appState) == nil)
        await first.value
        #expect(server.requestedPaths.count { $0 == "/Users/AuthenticateByName" } == 1)
        #expect(appState.account.session?.userID == "ana")
        #expect(model.password.isEmpty)
        #expect(!model.isWorking)
    }

    @Test
    func whatIsMissingIsAskedForInsteadOfFailing() async throws {
        let server = StubServer { request in
            request.url?.path == "/Users/AuthenticateByName" ? .init(status: 401) : .init(json: Self.library)
        }
        let appState = try makeAppState(server: server)
        #expect(await model.connectToTypedAddress(appState: appState) == nil)
        #expect(model.missingField == .address)
        #expect(server.requestedPaths.isEmpty)

        model.address = "library.test"
        #expect(await model.connectToTypedAddress(appState: appState)?.id == "home")
        #expect(model.signIn(appState: appState) == nil)
        #expect(model.missingField == .username)

        // Some people have no password, so it's only asked for after the library turns them down.
        model.username = "Ana"
        await model.signIn(appState: appState)?.value
        #expect(model.missingField == .password)
        #expect(model.errorMessage != nil)
        #expect(appState.account.session == nil)
    }

    @Test
    func aLibraryThatDoesNotAnswerIsExplained() async throws {
        let appState = try makeAppState(server: StubServer { _ in .init(status: 503) })
        model.address = "library.test"
        #expect(await model.connectToTypedAddress(appState: appState) == nil)
        #expect(model.errorMessage != nil)
        #expect(model.library == nil)
        #expect(!model.isWorking)
    }

    @Test
    func anApprovedCodeSignsInAndLeavingForgetsIt() async throws {
        let isApproved = Flag()
        let appState = try await connected(to: StubServer { request in
            switch request.url?.path {
            case "/QuickConnect/Enabled": .init(json: "true")
            case "/QuickConnect/Initiate": .init(json: #"{"Code":"123456","Secret":"secret","Authenticated":false}"#)
            case "/QuickConnect/Connect":
                .init(json: #"{"Code":"123456","Secret":"secret","Authenticated":\#(isApproved.isSet)}"#)
            case "/Users/AuthenticateWithQuickConnect":
                .init(json: #"{"AccessToken":"token","User":{"Id":"ana","Name":"Ana"}}"#)
            default: .init(json: Self.library)
            }
        })
        await model.showCode(appState: appState)?.value
        #expect(model.code == "123456")
        model.cancel()
        #expect(model.code == nil)
        #expect(model.errorMessage == nil)

        isApproved.set()
        await model.showCode(appState: appState)?.value
        #expect(await eventually { appState.account.session?.userID == "ana" })

        model.chooseAnotherLibrary()
        #expect(model.library == nil)
        #expect(model.code == nil)
    }

    /// Someone else's sign-in must not take over after they changed their mind.
    @Test
    func leavingWhileSigningInChangesNothing() async throws {
        try store.save(StubServer.session(user: "ben"))
        let gate = Gate()
        let appState = try await connected(to: StubServer { request in
            request.url?.path == "/Users/AuthenticateByName"
                ? .init(json: #"{"AccessToken":"token","User":{"Id":"ana","Name":"Ana"}}"#, gate: gate)
                : .init(json: Self.library)
        })
        model.username = "Ana"
        model.password = "secret"
        let signingIn = try #require(model.signIn(appState: appState))
        #expect(await eventually { gate.isReached })
        model.cancel()
        gate.open()
        await signingIn.value
        #expect(appState.account.session?.userID == "ben")
        #expect(appState.account.savedProfiles.map(\.session.userID) == ["ben"])
        #expect(model.errorMessage == nil)
        #expect(!model.isWorking)
    }

    @Test
    func leavingWhileACodeIsShownChangesNothing() async throws {
        try store.save(StubServer.session(user: "ben"))
        let gate = Gate()
        let server = StubServer { request in
            switch request.url?.path {
            case "/QuickConnect/Enabled": .init(json: "true")
            case "/QuickConnect/Initiate": .init(json: #"{"Code":"123456","Secret":"secret","Authenticated":false}"#)
            case "/QuickConnect/Connect":
                .init(json: #"{"Code":"123456","Secret":"secret","Authenticated":true}"#, gate: gate)
            case "/Users/AuthenticateWithQuickConnect":
                .init(json: #"{"AccessToken":"token","User":{"Id":"ana","Name":"Ana"}}"#)
            default: .init(json: Self.library)
            }
        }
        let appState = try await connected(to: server)
        await model.showCode(appState: appState)?.value
        #expect(await eventually { gate.isReached })
        model.cancel()
        gate.open()
        #expect(await stays(for: .milliseconds(300)) { appState.account.session?.userID == "ben" })
        #expect(!server.requestedPaths.contains("/Users/AuthenticateWithQuickConnect"))
        #expect(model.errorMessage == nil)
    }

    private nonisolated static let library = #"{"Id":"home","ServerName":"Home","Version":"12.4.0"}"#

    private var address: URL {
        get throws { try #require(URL(string: "https://library.test")) }
    }

    private func connected(to server: StubServer) async throws -> AppState {
        let appState = try makeAppState(server: server)
        model.address = "https://library.test"
        #expect(await model.connectToTypedAddress(appState: appState) != nil)
        return appState
    }
}
