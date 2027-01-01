/// The server counts time in ten-millionths of a second.
public enum Ticks {
    public static let perSecond: Int32 = 10_000_000

    public static func seconds(_ ticks: Int64) -> Double {
        Double(ticks) / Double(perSecond)
    }

    public static func count(in seconds: Double) -> Int64 {
        Int64(seconds * Double(perSecond))
    }
}
