@testable import CinewispCore
import Foundation
import Security
import Testing

struct KeychainCredentialDataStoreTests {
    private let keychain = TestKeychain()

    private var store: KeychainCredentialDataStore { KeychainCredentialDataStore(keychain: keychain.asKeychain) }

    @Test
    func keepsReplacesAndForgetsSignIns() throws {
        #expect(try store.load() == nil)
        try store.save(Data("ana".utf8))
        #expect(try store.load() == Data("ana".utf8))
        try store.save(Data("ben".utf8))
        #expect(try store.load() == Data("ben".utf8))
        try store.delete()
        #expect(try store.load() == nil)
        // Nothing is left to forget, which is fine.
        try store.delete()
    }

    /// Downloads and widgets go on while the device is locked, but not before it was unlocked once.
    @Test
    func signInsCanBeReadWhileTheDeviceIsLocked() throws {
        try store.save(Data("ana".utf8))
        #expect(keychain.item?[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlock as String)
#if os(macOS)
        #expect(keychain.item?[kSecUseDataProtectionKeychain as String] as? Bool == true)
#endif
    }

    /// Someone whose sign-in can't be read right now must not look like someone who never signed in.
    @Test
    func aLockedDeviceIsNotTheSameAsNoSignIn() throws {
        try store.save(Data("ana".utf8))
        keychain.refusal = errSecInteractionNotAllowed
        #expect(throws: CredentialStoreError.self) { try store.load() }
        #expect(throws: CredentialStoreError.self) { try store.save(Data("ben".utf8)) }
        #expect(throws: CredentialStoreError.self) { try store.delete() }
        keychain.refusal = nil
        #expect(try store.load() == Data("ana".utf8))
    }
}

/// Holds one item and answers with the system's own codes.
private final class TestKeychain: @unchecked Sendable {
    private let lock = NSLock()
    private var storedItem: [String: Any]?
    private var storedRefusal: OSStatus?

    var item: [String: Any]? { lock.withLock { storedItem } }

    var refusal: OSStatus? {
        get { lock.withLock { storedRefusal } }
        set { lock.withLock { storedRefusal = newValue } }
    }

    var asKeychain: Keychain {
        Keychain(
            copy: { [self] _ in
                let status = answer { $0 == nil ? errSecItemNotFound : errSecSuccess }
                return (status, status == errSecSuccess ? item?[kSecValueData as String] as? Data : nil)
            },
            add: { [self] new in
                answer { item in
                    guard item == nil else { return errSecDuplicateItem }
                    item = new
                    return errSecSuccess
                }
            },
            update: { [self] _, values in
                answer { item in
                    guard item != nil else { return errSecItemNotFound }
                    item?.merge(values) { _, new in new }
                    return errSecSuccess
                }
            },
            delete: { [self] _ in
                answer { item in
                    defer { item = nil }
                    return item == nil ? errSecItemNotFound : errSecSuccess
                }
            }
        )
    }

    private func answer(_ action: (inout [String: Any]?) -> OSStatus) -> OSStatus {
        lock.withLock { storedRefusal ?? action(&storedItem) }
    }
}
