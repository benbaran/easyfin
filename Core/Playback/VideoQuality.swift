import Foundation

public enum VideoQuality: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case saveData
    case best

    /// High enough that the server sends nearly every original file unchanged.
    public static let unlimitedBitrate = 120_000_000
    /// A clear picture on a phone or tablet for about 2 GB an hour.
    static let dataSavingBitrate = 4_000_000

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic:
            return "Automatic"
        case .saveData:
            return "Save Data"
        case .best:
            return "Best"
        }
    }

    public var explanation: String {
        switch self {
        case .automatic:
#if os(tvOS)
            return "Best picture your connection allows."
#else
#if os(macOS)
            return "Best picture, or less data in Low Data Mode and on a personal hotspot."
#else
            return "Best picture on Wi-Fi, less data on cellular or in Low Data Mode."
#endif
#endif
        case .saveData:
            return "Uses less data everywhere. The picture may be less sharp."
        case .best:
#if os(tvOS)
            return "Best picture always. Playback may pause on a slow connection."
#else
            return "Best picture everywhere. This can use a lot of cellular data."
#endif
        }
    }

    /// - Parameter isDataLimited: Whether the device is on cellular, a personal hotspot, or Low Data Mode.
    public func maxBitrate(isDataLimited: Bool) -> Int {
        switch self {
        case .automatic:
            return isDataLimited ? Self.dataSavingBitrate : Self.unlimitedBitrate
        case .saveData:
            return Self.dataSavingBitrate
        case .best:
            return Self.unlimitedBitrate
        }
    }
}
