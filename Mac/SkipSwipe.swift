/// Two fingers that move sideways on a trackpad, and the moment of the video they reach.
struct SkipSwipe {
    /// Moving the fingers a little skips ten seconds. Moving them fast across the trackpad skips more than a minute.
    private static let secondsPerPoint = 0.1
    /// Less than this could be an accident, and doesn't show a direction yet.
    private static let smallestMove = 12.0

    private let start: Double
    private let duration: Double
    private var across = 0.0
    private var upOrDown = 0.0
    private var isSideways: Bool?

    init(from start: Double = 0, duration: Double = 0) {
        self.start = start
        self.duration = duration
    }

    mutating func move(x distance: Double, y otherDistance: Double) {
        across += distance
        upOrDown += otherDistance
        if isSideways == nil, max(abs(across), abs(upOrDown)) >= Self.smallestMove {
            isSideways = abs(across) > abs(upOrDown) * 2
        }
    }

    /// `nil` until the fingers clearly move sideways. A swipe that began upward or downward never counts.
    var seconds: Double? {
        guard isSideways == true, duration > 0 else { return nil }
        return min(max(start + across * Self.secondsPerPoint, 0), duration)
    }
}
