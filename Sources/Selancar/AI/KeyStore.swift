import Foundation
import Security
import SelancarAI

/// API keys in the Keychain of this Mac. They are readable only while the Mac is unlocked, and never go to iCloud.
nonisolated final class KeychainKeys: KeyStorage {
    private let service: String
    private let label: String
    /// A part of the Keychain that macOS opens only to programs with our signature and the right for it, for reading and writing.
    private let group: String?

    init(service: String = "com.akalstack.selancar.api-keys", label: String = "Selancar API key", group: String? = nil) {
        (self.service, self.label, self.group) = (service, label, group)
    }

    private func query(_ id: String) -> [CFString: Any] { place.merging([kSecAttrAccount: id]) { $1 } }

    private var place: [CFString: Any] {
        var place: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        // Said in both cases, so neither ever finds or removes what belongs to the other.
        place[kSecUseDataProtectionKeychain] = group != nil
        if let group { place[kSecAttrAccessGroup] = group }
        return place
    }

    /// The names of everything that is here. Nil when the Keychain did not say.
    var ids: [String]? {
        var query = place
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitAll
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess: return (result as? [[CFString: Any]])?.compactMap { $0[kSecAttrAccount] as? String }
        case errSecItemNotFound: return []
        default: return nil
        }
    }

    /// The group with this ending that this copy of Selancar may use, as its signature says. Nil in a build without our
    /// certificate and Apple's profile.
    static func group(_ ending: String) -> String? {
        guard OwnSignature.isWhole, let me = SecTaskCreateFromSelf(nil),
            let mine = SecTaskCopyValueForEntitlement(me, "keychain-access-groups" as CFString, nil) as? [String]
        else { return nil }
        return mine.first { $0.hasSuffix(".com.akalstack.selancar.\(ending)") }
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

/// Whether the app on the disk is still what was signed. Somebody could copy it, change what lies beside the program, and start
/// that: macOS looks only at the program itself.
nonisolated enum OwnSignature {
    /// With everything that belongs to the app, also inside Chromium. Takes a moment, so only when it is needed.
    static let isWhole: Bool = {
        // Without these macOS only looks at the outside of what lies in the app.
        let deep = SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        return mine.map { SecStaticCodeCheckValidity($0, deep, nil) == errSecSuccess } ?? false
    }()

    /// Whether the app may be told from outside what to do, for trying it. Decided by the program that runs and its seal, never
    /// by where it lies or what it is called: whoever starts it chooses that.
    static let takesOptions: Bool = {
        // What cannot be read counts as ours, which takes none.
        guard let about else { return false }
        if (about[kSecCodeInfoPList] as? [String: Any])?["SelancarTakesOptions"] as? Bool == true { return true }
        // The bare program, as it lies in the folder where it was built.
        return about[kSecCodeInfoTeamIdentifier] == nil && Bundle.main.bundleURL.pathExtension.lowercased() != "app"
    }()

    /// What the seal says, with the note about the app as it was signed, and not what lies beside the program now.
    nonisolated(unsafe) private static let about: [CFString: Any]? = {
        var about: CFDictionary?
        guard let mine,
            SecCodeCopySigningInformation(mine, SecCSFlags(rawValue: kSecCSSigningInformation), &about) == errSecSuccess
        else { return nil }
        return about as? [CFString: Any]
    }()

    /// The app on the disk that belongs to the program that runs, when macOS finds that both are the same.
    nonisolated(unsafe) private static let mine: SecStaticCode? = {
        var running: SecCode?, app: SecStaticCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
            SecCodeCheckValidity(running, [], nil) == errSecSuccess, SecCodeCopyStaticCode(running, [], &app) == errSecSuccess
        else { return nil }
        return app
    }()
}
