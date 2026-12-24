import Foundation
import Security
import SelancarAI

/// API keys in the Keychain of this Mac. They are readable only while the Mac is unlocked, and never go to iCloud.
nonisolated final class KeychainKeys: KeyStorage {
    private let service: String
    private let label: String

    init(service: String = "com.akalstack.selancar.api-keys", label: String = "Selancar API key") {
        (self.service, self.label) = (service, label)
    }

    private func query(_ id: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: id]
    }

    func read(id: String) -> String? {
        var query = query(id)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(id: String, key: String) -> Bool {
        remove(id: id)
        var item = query(id)
        item[kSecValueData] = Data(key.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrSynchronizable] = false
        item[kSecAttrLabel] = label
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func remove(id: String) { SecItemDelete(query(id) as CFDictionary) }
}

/// For tests and scratch runs. Nothing reaches the Keychain.
nonisolated final class KeysInMemory: KeyStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: String] = [:]

    func read(id: String) -> String? { lock.withLock { keys[id] } }
    func write(id: String, key: String) -> Bool {
        lock.withLock { keys[id] = key }
        return true
    }
    func remove(id: String) { lock.withLock { keys[id] = nil } }
}
