import Foundation
import Security

public enum CredentialStoreError: LocalizedError, Sendable {
    case keychain(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .keychain(let status):
            return "The saved Jellyfin session could not be accessed (Keychain \(status))."
        }
    }
}

struct KeychainCredentialDataStore: CredentialDataStoring {
    private static let service = "io.github.benbaran.easyfin.session"
    private static let account = "current"

    func load() throws -> Data? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(Self.baseQuery(returningData: true) as CFDictionary, &item)
#if targetEnvironment(simulator)
        if status == errSecMissingEntitlement {
            return SimulatorCredentialCache.shared.value
        }
#endif
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw CredentialStoreError.keychain(status)
        }
        return data
    }

    func save(_ data: Data) throws {
        let baseQuery = Self.baseQuery()
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemCopyMatching(baseQuery as CFDictionary, nil)
        if status == errSecItemNotFound {
            let addStatus = SecItemAdd(baseQuery.merging(values) { _, new in new } as CFDictionary, nil)
#if targetEnvironment(simulator)
            if addStatus == errSecMissingEntitlement {
                SimulatorCredentialCache.shared.value = data
                return
            }
#endif
            guard addStatus == errSecSuccess else {
                throw CredentialStoreError.keychain(addStatus)
            }
            return
        }
#if targetEnvironment(simulator)
        if status == errSecMissingEntitlement {
            SimulatorCredentialCache.shared.value = data
            return
        }
#endif
        guard status == errSecSuccess else {
            throw CredentialStoreError.keychain(status)
        }
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, values as CFDictionary)
#if targetEnvironment(simulator)
        if updateStatus == errSecMissingEntitlement {
            SimulatorCredentialCache.shared.value = data
            return
        }
#endif
        guard updateStatus == errSecSuccess else {
            throw CredentialStoreError.keychain(updateStatus)
        }
    }

    func delete() throws {
        let status = SecItemDelete(Self.baseQuery() as CFDictionary)
#if targetEnvironment(simulator)
        if status == errSecMissingEntitlement {
            SimulatorCredentialCache.shared.value = nil
            return
        }
#endif
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialStoreError.keychain(status)
        }
    }

    #if targetEnvironment(simulator)
    private final class SimulatorCredentialCache: @unchecked Sendable {
        static let shared = SimulatorCredentialCache()

        private let lock = NSLock()
        private var storedValue: Data?

        var value: Data? {
            get {
                lock.withLock { storedValue }
            }
            set {
                lock.withLock {
                    storedValue = newValue
                }
            }
        }
    }
    #endif

    private static func baseQuery(returningData: Bool = false) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
#if os(macOS)
        // The keychain iPhone uses. The older one asks for the Mac's password after an update.
        query[kSecUseDataProtectionKeychain as String] = true
#endif
        if returningData {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
        }
        return query
    }
}
