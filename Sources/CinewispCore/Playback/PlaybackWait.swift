/// Why a video isn't moving right now, in words anyone can follow.
public enum PlaybackWait: Equatable, Sendable {
    /// The library is finding the video, or sending its beginning.
    case opening
    /// The library is making a version that this device can play.
    case converting
    /// The next part hasn't arrived yet.
    case loading
    /// The next part isn't converted yet.
    case catchingUp
    /// The video broke off, and the app is opening it again at the same moment.
    case reconnecting
    /// The library doesn't answer.
    case unreachable
    /// This device has no connection.
    case offline

    /// What to blame, most certain first.
    public init(isOffline: Bool, isReachable: Bool, isReconnecting: Bool, isConverting: Bool, hasPlayed: Bool) {
        if isOffline {
            self = .offline
        } else if isReconnecting {
            self = .reconnecting
        } else if !isReachable {
            self = .unreachable
        } else if hasPlayed {
            self = isConverting ? .catchingUp : .loading
        } else {
            self = isConverting ? .converting : .opening
        }
    }

    public func title(isMusic: Bool = false) -> String {
        switch self {
        case .opening:
            isMusic ? "Getting your music ready…" : "Getting your video ready…"
        case .converting, .catchingUp:
            isMusic ? "Converting this song…" : "Converting this video…"
        case .loading:
            "Loading…"
        case .reconnecting:
            "Reconnecting…"
        case .unreachable:
            "Your library isn't answering"
        case .offline:
            "You're not connected"
        }
    }

    /// - Parameter isLong: Whether this has taken long enough that someone may wonder.
    public func detail(isLong: Bool) -> String? {
        switch self {
        case .unreachable:
            return "Check that it's turned on. Playback continues by itself when it answers."
        case .offline:
            return "Playback continues by itself when you're back online."
        case .opening where isLong:
            return "This is taking longer than usual."
        case .converting where isLong:
            return "Your library is changing it so it can play here. This can take a minute."
        case .loading where isLong:
            return "The connection to your library is slow. Playback continues by itself."
        case .catchingUp where isLong:
            return "Your library can't convert it as fast as it plays. Playback continues by itself."
        default:
            return nil
        }
    }

    /// Whether a smaller picture would arrive sooner.
    public var isShorterWithLowerQuality: Bool {
        switch self {
        case .converting, .loading, .catchingUp: true
        case .opening, .reconnecting, .unreachable, .offline: false
        }
    }
}
