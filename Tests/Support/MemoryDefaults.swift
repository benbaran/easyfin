import Foundation

/// Saved settings that nobody else sees. Unlike a suite of their own, they leave no file behind.
/// Every way to change a setting is replaced, because the original would change the real ones.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    override func object(forKey name: String) -> Any? { lock.withLock { values[name] } }
    override func set(_ value: Any?, forKey name: String) { lock.withLock { values[name] = value } }
    override func removeObject(forKey name: String) { set(nil as Any?, forKey: name) }

    override func set(_ value: Bool, forKey name: String) { set(value as Any?, forKey: name) }
    override func set(_ value: Int, forKey name: String) { set(value as Any?, forKey: name) }
    override func set(_ value: Double, forKey name: String) { set(value as Any?, forKey: name) }
    override func set(_ value: Float, forKey name: String) { set(value as Any?, forKey: name) }
    override func set(_ value: URL?, forKey name: String) { set(value as Any?, forKey: name) }

    override func data(forKey name: String) -> Data? { object(forKey: name) as? Data }
    override func string(forKey name: String) -> String? { object(forKey: name) as? String }
    override func stringArray(forKey name: String) -> [String]? { object(forKey: name) as? [String] }
    override func bool(forKey name: String) -> Bool { object(forKey: name) as? Bool ?? false }
    override func integer(forKey name: String) -> Int { object(forKey: name) as? Int ?? 0 }
    override func double(forKey name: String) -> Double { object(forKey: name) as? Double ?? 0 }
}
