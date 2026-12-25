import Foundation
import LocalAuthentication
import SelancarCore
import Security

/// Where the passkeys of one profile lie. Slow, so never on the main thread.
nonisolated protocol PasskeyStorage: Sendable {
    /// What may be known without asking. Nil when the place cannot be opened.
    func all() -> [Passkey]?
    /// Never replaces one.
    func add(_ passkey: Passkey, _ key: PasskeyKey) -> Bool
    /// - Parameter person: Has said yes. Without that, macOS asks by itself or gives nothing.
    func key(of id: Data, _ person: PersonsYes) -> PasskeyKey?
    func update(_ passkey: Passkey) -> Bool
    func remove(_ id: Data) -> Bool
    /// - Returns: False when something may still be there.
    func removeAll() -> Bool
}

/// The yes of a person, on its way to where the keys are read. One question has one context, and nobody else uses it meanwhile.
nonisolated struct PersonsYes: @unchecked Sendable {
    let context: LAContext
}

/// In a part of the Keychain that macOS opens only to Selancar. Each passkey is two entries: what is known of it, and its key,
/// which macOS gives out only after Touch ID or the password of the Mac. Both stay on this Mac.
nonisolated struct KeychainPasskeys: PasskeyStorage {
    private let group: String
    private let service: String

    init(group: String, profile: Profile.ID) { self.init(group: group, name: profile.value.uuidString) }
    init(group: String, name: String) { (self.group, service) = (group, "com.akalstack.selancar.passkeys.\(name)") }

    /// What macOS wants to see before it gives out a key.
    static var rule: SecAccessControl? {
        SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil)
    }

    private func about(_ id: Data? = nil) -> [CFString: Any] { place(service, id) }
    private func key(_ id: Data? = nil) -> [CFString: Any] { place(service + ".keys", id) }

    private func place(_ service: String, _ id: Data?) -> [CFString: Any] {
        var place: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: group,
        ]
        if let id { place[kSecAttrAccount] = id.base64EncodedString() }
        return place
    }

    func all() -> [Passkey]? {
        let query = about().merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitAll]) { $1 }
        var found: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &found) {
        case errSecSuccess: return (found as? [Data])?.compactMap { try? JSONDecoder().decode(Passkey.self, from: $0) }
        case errSecItemNotFound: return []
        default: return nil
        }
    }

    func add(_ passkey: Passkey, _ key: PasskeyKey) -> Bool {
        guard key.belongs(to: passkey), let rule = Self.rule, let data = try? JSONEncoder().encode(passkey),
            var secret = try? key.kept()
        else { return false }
        defer { secret.resetBytes(in: secret.startIndex..<secret.endIndex) }
        let label = "Selancar passkey"
        let keyItem = self.key(passkey.id).merging([
            kSecValueData: secret, kSecAttrAccessControl: rule, kSecAttrSynchronizable: false, kSecAttrLabel: label,
        ]) { $1 }
        // The key first: one that nobody knows of does no harm, and a name without its key does.
        guard SecItemAdd(keyItem as CFDictionary, nil) == errSecSuccess else { return false }
        let aboutItem = about(passkey.id).merging([
            kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecAttrSynchronizable: false, kSecAttrLabel: label,
        ]) { $1 }
        guard SecItemAdd(aboutItem as CFDictionary, nil) == errSecSuccess else {
            SecItemDelete(self.key(passkey.id) as CFDictionary)
            return false
        }
        return true
    }

    func key(of id: Data, _ person: PersonsYes) -> PasskeyKey? {
        let query = key(id).merging([kSecReturnData: true, kSecUseAuthenticationContext: person.context]) { $1 }
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? PasskeyKey(kept: data)
    }

    func update(_ passkey: Passkey) -> Bool {
        guard let data = try? JSONEncoder().encode(passkey) else { return false }
        return SecItemUpdate(about(passkey.id) as CFDictionary, [kSecValueData: data] as CFDictionary) == errSecSuccess
    }

    func remove(_ id: Data) -> Bool {
        let key = SecItemDelete(key(id) as CFDictionary)
        guard key == errSecSuccess || key == errSecItemNotFound else { return false }
        return SecItemDelete(about(id) as CFDictionary) == errSecSuccess
    }

    func removeAll() -> Bool {
        // The keys first, so what is left over still shows that there is something.
        [key(), about()].allSatisfy { [errSecSuccess, errSecItemNotFound].contains(SecItemDelete($0 as CFDictionary)) }
    }
}

/// For tests and scratch runs. Nothing reaches the Keychain, and everything is gone at the end.
nonisolated final class PasskeysInMemory: PasskeyStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [Data: (about: Passkey, key: PasskeyKey)] = [:]
    /// For tests: a full disk, or a Keychain that says no.
    var isFull = false

    func all() -> [Passkey]? { lock.withLock { kept.values.map(\.about) } }
    func add(_ passkey: Passkey, _ key: PasskeyKey) -> Bool {
        lock.withLock {
            guard !isFull, kept[passkey.id] == nil, key.belongs(to: passkey) else { return false }
            kept[passkey.id] = (passkey, key)
            return true
        }
    }
    func key(of id: Data, _ person: PersonsYes) -> PasskeyKey? { lock.withLock { kept[id]?.key } }
    func update(_ passkey: Passkey) -> Bool {
        lock.withLock {
            guard !isFull, kept[passkey.id] != nil else { return false }
            kept[passkey.id]?.about = passkey
            return true
        }
    }
    func remove(_ id: Data) -> Bool { lock.withLock { kept.removeValue(forKey: id) != nil } }
    func removeAll() -> Bool {
        lock.withLock {
            guard !isFull else { return false }
            kept = [:]
            return true
        }
    }
}
