import CinewispCore
import Testing

struct PlaybackWaitTests {
    private static let all: [PlaybackWait] = [
        .opening, .converting, .loading, .catchingUp, .reconnecting, .unreachable, .offline
    ]

    @Test
    func blamesWhatIsMostCertain() {
        func wait(
            offline: Bool = false, reachable: Bool = true, reconnecting: Bool = false,
            converting: Bool = false, played: Bool = false
        ) -> PlaybackWait {
            PlaybackWait(
                isOffline: offline, isReachable: reachable, isReconnecting: reconnecting,
                isConverting: converting, hasPlayed: played
            )
        }
        #expect(wait() == .opening)
        #expect(wait(converting: true) == .converting)
        #expect(wait(played: true) == .loading)
        #expect(wait(converting: true, played: true) == .catchingUp)
        #expect(wait(reachable: false, converting: true) == .unreachable)
        #expect(wait(reachable: false, reconnecting: true) == .reconnecting)
        #expect(wait(offline: true, reachable: false, reconnecting: true) == .offline)
    }

    @Test
    func explainsMoreOnceAWaitIsLong() {
        for wait in Self.all where wait != .reconnecting {
            #expect(wait.detail(isLong: true) != nil)
        }
        // These need someone to do something, so they don't wait.
        #expect(Self.all.filter { $0.detail(isLong: false) != nil } == [.unreachable, .offline])
    }

    @Test
    func usesPlainWords() {
        for wait in Self.all {
            for isMusic in [true, false] {
                let words = wait.title(isMusic: isMusic) + " " + (wait.detail(isLong: true) ?? "")
                for term in ["Jellyfin", "server", "transcod", "buffer", "stream", "codec", "network"] {
                    #expect(!words.localizedCaseInsensitiveContains(term))
                }
            }
        }
        #expect(PlaybackWait.converting.title(isMusic: true).contains("song"))
        #expect(PlaybackWait.opening.title(isMusic: true).contains("music"))
    }

    @Test
    func suggestsLowerQualityOnlyWhenItHelps() {
        #expect(Self.all.filter(\.isShorterWithLowerQuality) == [.converting, .loading, .catchingUp])
    }
}
