import CryptoKit
import Foundation
import Security

protocol LockedKeyStore: Sendable {
    /// Nil only when there certainly is no key. Throws when that can't be told.
    func existing() throws -> SymmetricKey?
    /// Makes a key and proves that it was saved.
    func create() throws -> SymmetricKey
}

extension SymmetricKey {
    /// Tells which key an item was locked with, without giving the key away.
    var lockedID: String {
        var hash = SHA256()
        hash.update(data: Data("MyRoll Locked key".utf8))
        withUnsafeBytes { hash.update(bufferPointer: $0) }
        return hash.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// The one key for Locked, in the iPhone's Keychain.
///
/// Readable while the iPhone is unlocked, and moved to a new iPhone by encrypted backups. It isn't tied to
/// Face ID or the passcode, because changing either would destroy it. MyRoll never deletes or replaces it.
struct LockedKeychain: LockedKeyStore {
    var service = "com.myroll.gallery.locked"
    private static let account = "key-v1"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: Self.account]
    }

    func existing() throws -> SymmetricKey? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &found)
        switch status {
        case errSecSuccess:
            guard let data = found as? Data, data.count == 32 else { throw LockedError.keyUnavailable }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            return nil
        default:
            #if DEBUG && targetEnvironment(simulator)
            if status == errSecMissingEntitlement { return SimulatorKey.read() }
            #endif
            throw LockedError.keyUnavailable
        }
    }

    func create() throws -> SymmetricKey {
        let key = SymmetricKey(size: .bits256)
        var item = query
        item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let status = SecItemAdd(item as CFDictionary, nil)
        #if DEBUG && targetEnvironment(simulator)
        if status == errSecMissingEntitlement { SimulatorKey.save(key) }
        #endif
        // Also right when another key was saved a moment earlier: the saved one is the one that counts.
        guard let saved = try existing() else { throw LockedError.keyUnavailable }
        guard status == errSecDuplicateItem || saved == key else { throw LockedError.keyUnavailable }
        return saved
    }

}

#if DEBUG && targetEnvironment(simulator)
/// Our cloud builds aren't signed, and the simulator then refuses the Keychain. Never part of an iPhone build.
private enum SimulatorKey {
    private static var url: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("simulator-locked-key")
    }

    static func read() -> SymmetricKey? { (try? Data(contentsOf: url)).map { SymmetricKey(data: $0) } }
    static func save(_ key: SymmetricKey) { try? key.withUnsafeBytes { Data($0) }.write(to: url) }
}
#endif
