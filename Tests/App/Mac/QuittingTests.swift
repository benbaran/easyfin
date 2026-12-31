#if os(macOS)
@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

@MainActor
@Suite(.fewVideosAtOnce, .timeLimit(.minutes(2)))
struct QuittingTests: WholeAppTests {
    let store = CredentialStore(dataStore: MemoryCredentials())
    private let answer = Gate()

    @Test
    func theAppStaysOpenUntilTheLibraryKnowsWhereSomeoneStopped() async throws {
        let (appState, server) = try await playFilm()
        let hasQuit = Flag()
        let quit = Task {
            await appState.nowPlaying.stopBeforeQuitting(patience: .seconds(60))
            hasQuit.set()
        }
        #expect(await eventually { server.requestedPaths.contains("/Sessions/Playing/Stopped") })
        #expect(appState.nowPlaying.playback == nil)
        #expect(!hasQuit.isSet)
        answer.open()
        await quit.value
    }

    @Test
    func aLibraryThatNeverAnswersDoesNotKeepTheAppOpen() async throws {
        let (appState, _) = try await playFilm()
        await appState.nowPlaying.stopBeforeQuitting(patience: .milliseconds(100))
        #expect(appState.nowPlaying.playback == nil)
        answer.open()
    }

    /// A film that plays from a server that answers everything, but not where the film stopped.
    private func playFilm() async throws -> (AppState, StubServer) {
        try store.save(StubServer.session(user: "ana"))
        let server = StubServer { [answer] request in
            let path = request.url?.path ?? ""
            guard path.hasSuffix("PlaybackInfo") else {
                return .init(json: StubServer.items([])).held(by: path == "/Sessions/Playing/Stopped" ? answer : nil)
            }
            return .init(json: """
            {"PlaySessionId":"play","MediaSources":[{"Id":"source","Container":"mp4","SupportsDirectPlay":true,"MediaStreams":[]}]}
            """)
        }
        let appState = try makeAppState(server: server)
        appState.nowPlaying.play(item("film", type: "Movie"))
        let playback = try #require(appState.nowPlaying.playback)
        await playback.prepare()
        #expect(playback.player != nil)
        return (appState, server)
    }
}
#endif
