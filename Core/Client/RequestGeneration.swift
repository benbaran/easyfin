import Foundation

public struct RequestGeneration: Sendable, Equatable {
    private var value: UInt64

    public init() {
        value = 0
    }

    public var current: UInt64 {
        value
    }

    public mutating func begin() -> UInt64 {
        value &+= 1
        return value
    }

    public func isCurrent(_ generation: UInt64) -> Bool {
        value == generation
    }
}
